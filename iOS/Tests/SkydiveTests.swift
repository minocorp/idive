import CoreGraphics
import Foundation
import Testing
@testable import iDive

struct SkydiveTests {
    private var commands = SkydiveCommands(size: CGSize(width: 600, height: 1200))

    private mutating func step(_ command: JSON) -> Step? {
        if case .step(let step, _) = commands.interpret(command) { step } else { nil }
    }

    @Test mutating func `a click taps where the pointer goes`() {
        #expect(step(["type": "computer.click", "x": 300, "y": 600]) == .tap(CGPoint(x: 0.5, y: 0.5)))
        #expect(step(["type": "computer.click", "button": "right"]) == .hold(CGPoint(x: 0.5, y: 0.5)))
    }

    @Test mutating func `moving while pressed is a drag`() {
        _ = commands.interpret(["type": "computer.move", "x": 60, "y": 120])
        _ = commands.interpret(["type": "computer.drag"])
        _ = commands.interpret(["type": "computer.move", "x": 540, "y": 120])
        let expected = Step.drag(from: CGPoint(x: 0.1, y: 0.1), to: CGPoint(x: 0.9, y: 0.1))
        #expect(step(["type": "computer.release"]) == expected)
    }

    @Test mutating func `a negative scroll shows what is further down`() {
        guard case .touch(let start, let end, _) = step(["type": "computer.scroll", "dy": -20]) else {
            Issue.record("not a touch")
            return
        }
        #expect(start.y > end.y)
    }

    @Test mutating func `apps open by a marked text and other text is typed`() {
        #expect(step(["type": "computer.text", "text": "[[open:com.apple.Maps maps://?q=Seoul]]"])
            == .open(app: "com.apple.Maps", url: "maps://?q=Seoul"))
        #expect(step(["type": "computer.text", "text": "안녕"]) == .type("안녕", replacing: false, submitting: false))
    }

    @Test mutating func `answers, questions and unknown commands are told apart`() {
        #expect(commands.interpret(["type": "computer.ink", "tool": "text1", "text": "끝났어요."]) == .say("끝났어요."))
        #expect(commands.interpret(["type": "computer.confirm", "title": "Pay?"])
            == .ask(Approval(question: "Pay?", detail: "")))
        #expect(commands.interpret(["type": "computer.hotkey", "keys": ["cmd", "q"]]) == .unsupported)
        #expect(commands.interpret(["type": "computer.hangup"]) == .hangUp)
    }

    @Test func `only this sign-in's redirect is accepted`() {
        let redirect = SignInRedirect(state: "mine")
        #expect(redirect.code(in: "GET /auth/callback?code=abc&state=mine HTTP/1.1") == "abc")
        #expect(redirect.code(in: "GET /auth/callback?code=abc&state=other HTTP/1.1") == nil)
        #expect(redirect.code(in: "POST /auth/callback?code=abc&state=mine HTTP/1.1") == nil)
    }

    @Test func `the redirect server hands over the code`() async throws {
        let redirect = SignInRedirect(state: "mine")
        let code = try await redirect.waitForCode {
            Task {
                let url = URL(string: SignInRedirect.address + "?code=abc&state=mine")!
                _ = try? await URLSession.shared.data(from: url)
            }
        }
        #expect(code == "abc")
    }

    @Test func `the account is read from the identity token`() {
        let claims = Data(#"{"https://api.openai.com/auth":{"chatgpt_account_id":"acct_1"}}"#.utf8)
        #expect(ChatGPTAccount.accountID(in: "a.\(claims.base64URLEncodedString()).c") == "acct_1")
    }
}
