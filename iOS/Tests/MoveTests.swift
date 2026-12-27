import CoreGraphics
import Testing
@testable import iDive

struct MoveTests {
    private let grid = CGSize(width: 600, height: 1200)

    private func move(_ name: String, _ input: JSON) throws -> Move {
        try Move(Response.Call(name: name, input: input), on: grid)
    }

    @Test func `positions become fractions of the screen`() throws {
        let expected = Move.step(.tap(CGPoint(x: 0.5, y: 0.25)), label: "설정 열기")
        #expect(try move("tap", ["label": "설정 열기", "x": 300, "y": 300]) == expected)
    }

    @Test func `positions off the screen are refused`() {
        #expect(throws: Move.Mistake(explanation: "that point is off the screen")) {
            try move("tap", ["x": 601, "y": 300])
        }
    }

    @Test func `typing keeps Korean text as it is`() throws {
        let expected = Move.step(.type("10분 늦어요 🙏", replacing: true, submitting: false), label: "입력")
        #expect(try move("type", ["label": "입력", "text": "10분 늦어요 🙏", "replace": true]) == expected)
    }

    @Test func `an approval needs a question`() throws {
        let approval = Approval(question: "Pay ₩18,900?", detail: "")
        #expect(try move("ask_approval", ["question": "Pay ₩18,900?"]) == .ask(approval))
        #expect(throws: Move.Mistake.self) { try move("ask_approval", [:]) }
    }

    @Test func `every tool offered can be understood`() throws {
        let example: JSON = [
            "x": 1, "y": 1, "from_x": 1, "from_y": 1, "to_x": 9, "to_y": 9, "direction": "down", "distance": "page",
            "button": "back", "app": "com.apple.Maps", "text": "hi", "question": "Pay?",
        ]
        for tool in Tool.all { _ = try move(tool.name, example) }
    }

    @Test(arguments: Step.Direction.allCases, Step.Distance.allCases)
    func `scrolling stays clear of the screen edges`(direction: Step.Direction, distance: Step.Distance) {
        for center in [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1)] {
            guard case .touch(let start, let end, _) = Step.scroll(direction, distance, around: center) else { return }
            let isVertical = direction == .up || direction == .down
            let ends = isVertical ? [start.y, end.y] : [start.x, end.x]
            #expect(ends.allSatisfy { (0.119...0.881).contains($0) })
        }
    }

    @Test func `scrolling down moves the finger up`() {
        guard case .touch(let start, let end, _) = Step.scroll(.down, .page, around: CGPoint(x: 0.5, y: 0.5)) else { return }
        #expect(start.y > end.y)
    }
}
