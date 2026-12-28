import CoreGraphics
import Foundation
import Network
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

    @Test func `only this sign-in's code is accepted`() {
        #expect(ChatGPTAccount.code(in: URL(string: "idive://sign-in?code=abc&state=mine")!, state: "mine") == "abc")
        #expect(ChatGPTAccount.code(in: URL(string: "idive://sign-in?code=abc&state=other")!, state: "mine") == nil)
        #expect(ChatGPTAccount.code(in: URL(string: "idive://sign-in?error=access_denied&state=mine")!, state: "mine") == nil)
    }

    @Test func `only the return address becomes a link to iDive`() {
        #expect(SignInRedirect.link(for: "GET /auth/callback?code=a%2Fb&state=mine HTTP/1.1\r\nHost: x\r\n\r\n")
            == "idive://sign-in?code=a%2Fb&state=mine")
        #expect(SignInRedirect.link(for: "POST /auth/callback?code=abc HTTP/1.1\r\n\r\n") == nil)
        #expect(SignInRedirect.link(for: "GET /favicon.ico HTTP/1.1\r\n\r\n") == nil)
    }

    @Test func `the return address works again right after a sign-in, past a silent connection`() async throws {
        for _ in 1...2 {
            let link = try await SignInRedirect.relaying {
                try await Task.sleep(for: .milliseconds(300))
                let silent = NWConnection(host: "127.0.0.1", port: 1455, using: .tcp)
                silent.start(queue: .global())
                defer { silent.cancel() }
                let page = URL(string: SignInRedirect.address + "?code=abc&state=mine")!
                let (_, response) = try await URLSession.shared.data(from: page, delegate: StaysOnPage())
                return (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location")
            }
            #expect(link == "idive://sign-in?code=abc&state=mine")
        }
    }

    @Test func `the account is read from the identity token`() {
        let claims = Data(#"{"https://api.openai.com/auth":{"chatgpt_account_id":"acct_1"}}"#.utf8)
        #expect(ChatGPTAccount.accountID(in: "a.\(claims.base64URLEncodedString()).c") == "acct_1")
    }
}

nonisolated private final class StaysOnPage: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
}
