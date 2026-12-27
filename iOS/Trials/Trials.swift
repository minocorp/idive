import XCTest

nonisolated final class Trials: XCTestCase {
    private static let limit = Duration.seconds(60)

    private struct Trial: Sendable {
        let request: String
        let isDone: @MainActor (_ answer: String) -> Bool
    }

    private let trials = [
        Trial(request: "다크 모드로 바꿔줘") { _ in XCUIDevice.shared.appearance == .dark },
        Trial(request: "이 아이폰 iOS 버전 알려줘") { $0.contains(UIDevice.current.systemVersion) },
        Trial(request: "연락처에 한도윤 추가해줘. 번호는 010-1234-5678이야") { _ in
            shows("한도윤", in: "com.apple.MobileAddressBook") || shows("도윤 한", in: "com.apple.MobileAddressBook")
        },
        Trial(request: "미리 알림에 우유 사기 추가해줘") { _ in shows("우유 사기", in: "com.apple.reminders") },
        Trial(request: "내일 오후 3시에 치과 일정 넣어줘") { _ in shows("치과", in: "com.apple.mobilecal") },
        Trial(request: "사파리에서 example.com 열어줘") { _ in shows("Example Domain", in: "com.apple.mobilesafari") },
    ]

    @MainActor func testClaude() async throws { try await run(Claude(key: key("CLAUDE_KEY"))) }
    @MainActor func testGemini() async throws { try await run(Gemini(key: key("GEMINI_KEY"))) }

    private func key(_ name: String) throws -> String {
        let key = ProcessInfo.processInfo.environment[name] ?? ""
        try XCTSkipIf(key.isEmpty, "\(name) is not set")
        return key
    }

    @MainActor private func run(_ model: any VisionModel) async throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .light
        for trial in trials {
            XCUIDevice.shared.press(.home)
            let started = ContinuousClock.now
            let (answer, steps) = try await carryOut(trial.request, with: model)
            let seconds = started.duration(to: .now) / .seconds(1)
            let isDone = trial.isDone(answer)
            print("TRIAL \(isDone ? "✓" : "✗") \(Int(seconds))s \(steps) steps | \(trial.request) | \(answer)")
            XCTAssert(isDone, trial.request)
        }
    }

    @MainActor private func carryOut(
        _ request: String, with model: any VisionModel
    ) async throws -> (answer: String, steps: Int) {
        let (reports, continuation) = AsyncThrowingStream<Report, any Error>.makeStream()
        let pilot = ModelPilot(model: model, ears: Script(request))
        let flight = Task {
            do {
                try await pilot.fly(PhoneOpening { SimulatorControls() }) { continuation.yield($0) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let timeout = Task {
            try await Task.sleep(for: Self.limit)
            continuation.yield(.said("Out of time"))
        }
        defer {
            flight.cancel()
            timeout.cancel()
        }
        var steps = 0
        for try await report in reports {
            switch report {
            case .working: steps += 1
            case .asking: pilot.answer(approved: true)
            case .said(let answer): return (answer, steps)
            case .ignored: return ("", steps)
            case .hearing, .heard, .thinking, .idle: break
            }
        }
        return ("", steps)
    }
}

private func shows(_ text: String, in app: String) -> Bool {
    let app = XCUIApplication(bundleIdentifier: app)
    app.activate()
    let match = NSPredicate(format: "label CONTAINS %@", text)
    return app.descendants(matching: .any).matching(match).firstMatch.waitForExistence(timeout: 5)
}

private final class Script: Hearing {
    private let request: String

    init(_ request: String) { self.request = request }

    func open(_ report: @escaping (Heard) -> Void) async throws { report(.sentence(request)) }
    func close() {}
}
