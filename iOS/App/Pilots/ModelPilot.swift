import Foundation

final class ModelPilot: Pilot {
    private enum Event {
        case heard(Heard)
        case answer(approved: Bool)
        case end
    }

    private struct Thought {
        let words: String
        let task: Task<(Screen, Response), any Error>
    }

    /// Far more than any request needs, so a confused model can't run up a bill.
    private static let mostTurns = 60
    /// A playing video never holds still.
    private static let mostSecondLooks = 3
    private static let timeBetweenSteps = Duration.milliseconds(150)

    private let model: any VisionModel
    private let ears: any Hearing
    private let events = AsyncThrowingStream<Event, any Error>.makeStream()
    private var log = DiveLog()
    private var role = Role(instructions: "", tools: [])
    private var work: Task<Void, Never>?
    private var glance: Task<Screen, any Error>?
    private var thought: Thought?

    init(model: any VisionModel, ears: any Hearing) {
        self.model = model
        self.ears = ears
    }

    func hear(_ words: String) { events.continuation.yield(.heard(.sentence(words))) }
    func answer(approved: Bool) { events.continuation.yield(.answer(approved: approved)) }

    func fly(_ opening: PhoneOpening, report: @escaping @MainActor (Report) -> Void) async throws {
        defer {
            thought?.task.cancel()
            work?.cancel()
            ears.close()
        }
        try await ears.open { [events] in events.continuation.yield(.heard($0)) }
        let phone = try await opening.value
        role = Role(instructions: Instructions.forModel(apps: try await phone.apps), tools: Tool.all)
        Task { [model, role] in try? await model.warmUp(role) }
        Task { _ = try? await phone.screen }
        report(.idle)

        for try await event in events.stream {
            switch event {
            case .heard(.words(let words)) where words == thought?.words,
                 .heard(.pause(let words)) where words == thought?.words:
                continue
            case .heard(.words(let words)):
                await stop()
                glance = glance ?? Task { try await phone.screen }
                report(.hearing(words))
            case .heard(.pause(let words)):
                await stop()
                thought = startThinking(about: words, on: phone)
            case .heard(.sentence(let words)):
                let ready = thought?.words == words ? thought?.task : nil
                if ready == nil { await stop() }
                thought = nil
                glance = nil
                log.heard(words)
                report(.heard(words))
                work = Task { await carryOn(phone, startingWith: ready, report) }
            case .answer(let approved):
                await stop()
                log.answered(approved: approved)
                work = Task { await carryOn(phone, startingWith: nil, report) }
            case .end:
                return
            }
        }
    }

    private func stop() async {
        thought?.task.cancel()
        thought = nil
        work?.cancel()
        await work?.value
        work = nil
    }

    /// Thinks while the user may still go on, so the first step is ready once they don't.
    private func startThinking(about words: String, on phone: any Controls) -> Thought {
        var log = log
        log.heard(words)
        let glance = glance
        self.glance = nil
        return Thought(words: words, task: Task { try await think(log, on: phone, startingWith: glance?.value) })
    }

    private func carryOn(
        _ phone: any Controls,
        startingWith ready: Task<(Screen, Response), any Error>?,
        _ report: @MainActor (Report) -> Void
    ) async {
        do {
            var next = if let ready { try await ready.value } else { try await think(log, on: phone) }
            for _ in 0..<Self.mostTurns {
                guard try await act(on: next.1, seeing: next.0, phone, report) else { return }
                report(.thinking)
                next = try await think(log, on: phone)
            }
            report(.idle)
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            events.continuation.finish(throwing: error)
        }
    }

    /// Asks the model at once and starts over if the screen changes while it thinks.
    private func think(
        _ log: DiveLog,
        on phone: any Controls,
        startingWith glance: Screen? = nil
    ) async throws -> (Screen, Response) {
        var screen = if let glance { glance } else { try await phone.screen }
        for _ in 0..<Self.mostSecondLooks {
            let seen = screen
            let outcome = try await first(
                of: { .response(try await self.respond(to: log, seeing: seen)) },
                or: { .newScreen(try await phone.screen(differingFrom: seen)) }
            )
            switch outcome {
            case .response(let response): return (screen, response)
            case .newScreen(let newer): screen = newer
            }
        }
        return (screen, try await respond(to: log, seeing: screen))
    }

    private enum Outcome {
        case response(Response)
        case newScreen(Screen)
    }

    /// Doesn't wait for the slower one, as a task group would.
    private func first(
        of one: @escaping () async throws -> Outcome,
        or other: @escaping () async throws -> Outcome
    ) async throws -> Outcome {
        let (outcomes, continuation) = AsyncThrowingStream<Outcome, any Error>.makeStream()
        let racers = [one, other].map { racer in
            Task {
                do { continuation.yield(try await racer()) } catch { continuation.finish(throwing: error) }
            }
        }
        defer { racers.forEach { $0.cancel() } }
        for try await outcome in outcomes { return outcome }
        throw CancellationError()
    }

    private func respond(to log: DiveLog, seeing screen: Screen) async throws -> Response {
        try await model.respond(to: log.text(positions: model.grid(for: screen.size)), seeing: screen, as: role)
    }

    /// Returns whether there is more to do before the user speaks again.
    private func act(
        on response: Response,
        seeing screen: Screen,
        _ phone: any Controls,
        _ report: @MainActor (Report) -> Void
    ) async throws -> Bool {
        try Task.checkCancellation()
        for (index, call) in response.calls.enumerated() {
            let move: Move
            do {
                move = try Move(call, on: model.grid(for: screen.size))
            } catch {
                log.failed(call, error.explanation)
                return true
            }
            switch move {
            case .step(let step, let label):
                report(.working(label))
                if index > 0 { try await Task.sleep(for: Self.timeBetweenSteps) }
                do {
                    try await phone.perform(step)
                    log.did(call)
                } catch let failure as PhoneFailure {
                    guard failure != .lost else { throw failure }
                    log.failed(call, "the iPhone didn't accept it")
                    return true
                }
            case .ask(let approval):
                log.asked(approval)
                report(.asking(approval))
                return false
            case .ignore:
                report(.ignored)
                return false
            case .end:
                events.continuation.yield(.end)
                return false
            }
        }
        guard response.calls.isEmpty else { return true }
        guard !response.words.isEmpty else {
            report(.idle)
            return false
        }
        log.said(response.words)
        report(.said(response.words))
        return false
    }
}

private nonisolated extension Controls {
    func screen(differingFrom seen: Screen) async throws -> Screen {
        while true {
            let screen = try await screen
            if !screen.looksLike(seen) { return screen }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
