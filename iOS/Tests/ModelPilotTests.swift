import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import iDive

struct ModelPilotTests {
    @Test(.timeLimit(.minutes(1))) func `a request is carried out until the model answers`() async throws {
        let phone = FakePhone()
        let model = ScriptedModel([
            .calling("open", ["label": "설정 열기", "app": "com.apple.Preferences"]),
            .calling("tap", ["label": "Wi-Fi", "x": 500, "y": 500]),
            .saying("Wi-Fi를 켰어요."),
        ])
        let reports = try await fly(model, phone, saying: ["와이파이 켜줘"]) { $0 == .said("Wi-Fi를 켰어요.") }

        #expect(reports == [
            .idle, .hearing("와이파이 켜줘"), .heard("와이파이 켜줘"),
            .working("설정 열기"), .thinking, .working("Wi-Fi"), .thinking, .said("Wi-Fi를 켰어요."),
        ])
        #expect(phone.steps == ["open com.apple.Preferences", "touch 0.5 0.5"])
        #expect(model.logs.last?.contains("""
            User: 와이파이 켜줘
            Done: open {"app":"com.apple.Preferences","label":"설정 열기"}
            Done: tap {"label":"Wi-Fi","x":500,"y":500}
            """) == true)
    }

    @Test(.timeLimit(.minutes(1))) func `new words stop the old request and still get done`() async throws {
        let phone = FakePhone()
        let model = ScriptedModel([
            .calling("wait", ["label": "기다리기"]), .calling("wait", ["label": "기다리기"]),
            .calling("press", ["label": "뒤로", "button": "back"]), .saying("돌아왔어요."),
        ])
        let reports = try await fly(model, phone, saying: ["검색해줘", "아니 뒤로 가"]) { $0 == .said("돌아왔어요.") }

        #expect(reports.contains(.heard("아니 뒤로 가")))
        #expect(phone.steps.last == "touch 0.0 0.5")
    }

    @Test(.timeLimit(.minutes(1))) func `nothing is pressed until the user approves`() async throws {
        let phone = FakePhone()
        let approval = Approval(question: "Pay ₩18,900?", detail: "Coffee")
        let model = ScriptedModel([
            .calling("ask_approval", ["question": "Pay ₩18,900?", "detail": "Coffee"]),
            .calling("tap", ["label": "결제", "x": 500, "y": 900]),
            .saying("결제했어요."),
        ])
        var stepsWhenAsked: [String]?
        let ears = FakeEars()
        let pilot = ModelPilot(model: model, ears: ears)
        _ = try await collect(pilot, ears, phone, saying: ["커피 주문해줘"]) { report in
            if report == .asking(approval) {
                stepsWhenAsked = phone.steps
                pilot.answer(approved: true)
            }
            return report == .said("결제했어요.")
        }
        #expect(stepsWhenAsked == [])
        #expect(phone.steps == ["touch 0.5 0.9"])
        #expect(model.logs.last?.contains("User approved it.") == true)
    }

    @Test(.timeLimit(.minutes(1))) func `a mistake goes back to the model instead of the phone`() async throws {
        let phone = FakePhone()
        let model = ScriptedModel([.calling("tap", ["x": 5000, "y": 1]), .saying("안 되네요.")])
        _ = try await fly(model, phone, saying: ["눌러줘"]) { $0 == .said("안 되네요.") }
        #expect(phone.steps.isEmpty)
        #expect(model.logs.last?.contains("Failed: tap {\"x\":5000,\"y\":1} (that point is off the screen)") == true)
    }

    @Test(.timeLimit(.minutes(1))) func `the model thinks at a pause but does nothing yet`() async throws {
        let phone = FakePhone()
        let model = ScriptedModel([.calling("tap", ["label": "탭", "x": 500, "y": 500])])
        let ears = FakeEars()
        ears.pauseBeforeEnd = .seconds(60)
        _ = try await collect(ModelPilot(model: model, ears: ears), ears, phone, saying: ["눌러줘"]) { report in
            report == .hearing("눌러줘")
        } andThen: {
            while model.logs.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            try await Task.sleep(for: .milliseconds(300))
        }
        #expect(model.logs.count == 1)
        #expect(model.logs.first?.contains("User: 눌러줘") == true)
        #expect(phone.steps.isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func `the model looks again when the screen changes while it thinks`() async throws {
        let phone = FakePhone()
        let model = SlowModel(changing: phone)
        let ears = FakeEars()
        _ = try await collect(ModelPilot(model: model, ears: ears), ears, phone, saying: ["뭐가 보여?"]) {
            $0 == .said("새 화면")
        }
        #expect(model.screens.withLock(\.self) == 2)
    }

    @Test(.timeLimit(.minutes(1))) func `words that weren't meant for iDive are ignored`() async throws {
        let phone = FakePhone()
        let model = ScriptedModel([.calling("ignore", [:])])
        let reports = try await fly(model, phone, saying: ["v."]) { $0 == .ignored }
        #expect(reports == [.idle, .hearing("v."), .heard("v."), .ignored])
        #expect(phone.steps.isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func `asking to stop ends the dive`() async throws {
        let ears = FakeEars()
        let pilot = ModelPilot(model: ScriptedModel([.calling("end", [:])]), ears: ears)
        let opening = PhoneOpening { FakePhone() }
        ears.sentences = ["이제 그만"]
        try await pilot.fly(opening) { _ in }
        #expect(ears.isClosed)
    }

    private func fly(
        _ model: ScriptedModel, _ phone: FakePhone, saying words: [String], until isLast: (Report) -> Bool
    ) async throws -> [Report] {
        let ears = FakeEars()
        return try await collect(ModelPilot(model: model, ears: ears), ears, phone, saying: words, until: isLast)
    }

    private func collect(
        _ pilot: ModelPilot, _ ears: FakeEars, _ phone: FakePhone, saying words: [String], until isLast: (Report) -> Bool,
        andThen finish: () async throws -> Void = {}
    ) async throws -> [Report] {
        ears.sentences = words
        let (stream, continuation) = AsyncStream<Report>.makeStream()
        let opening = PhoneOpening { phone }
        let flight = Task { try await pilot.fly(opening) { continuation.yield($0) } }
        defer { flight.cancel() }
        var reports: [Report] = []
        for await report in stream {
            reports.append(report)
            if isLast(report) { break }
        }
        try await finish()
        return reports
    }
}

final class FakeEars: Hearing {
    var sentences: [String] = []
    var pauseBeforeEnd = Duration.milliseconds(50)
    private(set) var isClosed = false

    func open(_ report: @escaping (Heard) -> Void) async throws {
        Task {
            for sentence in sentences {
                report(.words(sentence))
                report(.pause(sentence))
                try? await Task.sleep(for: pauseBeforeEnd)
                report(.sentence(sentence))
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    func close() { isClosed = true }
}

nonisolated final class ScriptedModel: VisionModel {
    private let script: Mutex<[Response]>
    private let seen = Mutex<[String]>([])

    var logs: [String] { seen.withLock(\.self) }

    init(_ script: [Response]) { self.script = Mutex(script) }

    func grid(for size: CGSize) -> CGSize { CGSize(width: 1000, height: 1000) }

    func warmUp(_ role: Role) async throws {}

    func respond(to log: String, seeing screen: Screen, as role: Role) async throws -> Response {
        seen.withLock { $0.append(log) }
        return script.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
    }
}

/// The screen changes during its first response.
nonisolated final class SlowModel: VisionModel {
    let screens = Mutex(0)
    private let phone: FakePhone

    init(changing phone: FakePhone) { self.phone = phone }

    func grid(for size: CGSize) -> CGSize { size }
    func warmUp(_ role: Role) async throws {}

    func respond(to log: String, seeing screen: Screen, as role: Role) async throws -> Response {
        let isFirst = screens.withLock { $0 += 1; return $0 == 1 }
        if isFirst {
            phone.mark.withLock { $0 = CGRect(x: 0, y: 0, width: 603, height: 700) }
            try await Task.sleep(for: .seconds(5))
        }
        return .saying(isFirst ? "옛 화면" : "새 화면")
    }
}

nonisolated extension Response {
    static func calling(_ name: String, _ input: JSON) -> Response { Response(words: "", calls: [Call(name: name, input: input)]) }
    static func saying(_ words: String) -> Response { Response(words: words, calls: []) }
}

nonisolated final class FakePhone: Controls {
    private let done = Mutex<[String]>([])
    var steps: [String] { done.withLock(\.self) }

    var apps: [InstalledApp] { [InstalledApp(id: "com.apple.Preferences", name: "설정")] }
    let mark = Mutex(CGRect.zero)
    var screen: Screen { Screen(Picture.png(width: 603, height: 1311, drawing: mark.withLock(\.self)))! }

    func touch(from start: CGPoint, to end: CGPoint, for duration: Duration) { record("touch \(start.x) \(start.y)") }
    func press(_ key: Key) { record("press \(key)") }
    func paste(_ text: String) { record("paste \(text)") }
    func open(_ app: String, at url: String?) { record("open \([app, url].compactMap(\.self).joined(separator: " "))") }

    private func record(_ step: String) { done.withLock { $0.append(step) } }
}
