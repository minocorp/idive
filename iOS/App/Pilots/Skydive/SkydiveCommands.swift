import CoreGraphics

nonisolated struct SkydiveCommands {
    enum Meaning: Equatable {
        case step(Step, label: String)
        case ask(Approval)
        case say(String)
        case nothing
        case unsupported
        case hangUp
    }

    let size: CGSize
    private var pointer = CGPoint(x: 0.5, y: 0.5)
    private var pressedAt: CGPoint?

    init(size: CGSize) {
        self.size = size
    }

    mutating func interpret(_ command: JSON) -> Meaning {
        switch command["type"]?.string {
        case "computer.move":
            pointer = point(in: command)
            return .nothing
        case "computer.click":
            pointer = point(in: command)
            return .step(command["button"] == "right" ? .hold(pointer) : .tap(pointer), label: "Tapping")
        case "computer.scroll":
            return scroll(command)
        case "computer.drag" where command["to"] == nil && command["x"] == nil, "computer.hold":
            pressedAt = pointer
            return .nothing
        case "computer.drag":
            let start = command["from"].map { point(in: $0) } ?? pointer
            pointer = point(in: command["to"] ?? command)
            return .step(.drag(from: start, to: pointer), label: "Dragging")
        case "computer.release":
            guard let start = pressedAt else { return .unsupported }
            pressedAt = nil
            pointer = point(in: command)
            return .step(start == pointer ? .hold(start) : .drag(from: start, to: pointer), label: "Holding")
        case "computer.text":
            return type(command["text"]?.string ?? "")
        case "computer.press", "computer.hotkey":
            return press(command)
        case "computer.confirm":
            let texts = ["title", "prompt", "text", "message", "description"].compactMap { command[$0]?.string }
            return .ask(Approval(question: texts.first ?? "Take the next step?", detail: texts.dropFirst().first ?? ""))
        case "computer.ink":
            let ink = command["ink"] ?? command
            guard let words = ink["text"]?.string, !words.isEmpty else { return .nothing }
            return .say(words)
        case "computer.wait", "computer.sleep":
            return .step(.wait(.milliseconds(300)), label: "Waiting")
        case "computer.inspect", "computer.stop", "computer.confirm.cancel", "computer.annotations.clear":
            return .nothing
        case "computer.hangup":
            return .hangUp
        default:
            return .unsupported
        }
    }

    private func scroll(_ command: JSON) -> Meaning {
        let across = command["dx"]?.number ?? 0
        let down = command["dy"]?.number ?? 0
        let isVertical = abs(down) >= abs(across)
        let amount = isVertical ? down : across
        guard amount != 0 else { return .unsupported }
        let direction: Step.Direction = isVertical ? (amount < 0 ? .down : .up) : (amount < 0 ? .right : .left)
        return .step(.scroll(direction, abs(amount) > 10 ? .page : .short, around: pointer), label: "Scrolling")
    }

    private func type(_ text: String) -> Meaning {
        guard let match = text.wholeMatch(of: /\[\[open:(\S+)(?: (\S+))?\]\]/) else {
            return text.isEmpty ? .unsupported : .step(.type(text, replacing: false, submitting: false), label: "Typing")
        }
        return .step(.open(app: String(match.1), url: match.2.map(String.init)), label: "Opening an app")
    }

    private func press(_ command: JSON) -> Meaning {
        let names = command["keys"]?.array.compactMap(\.string) ?? []
        let single = command["key"]?.string ?? command["name"]?.string
        switch (names + [single].compactMap(\.self)).joined(separator: "+").lowercased() {
        case "return", "enter": return .step(.press(.enter), label: "Pressing Return")
        case "backspace", "delete": return .step(.press(.delete), label: "Deleting")
        case "home": return .step(.press(.home), label: "Going Home")
        case "back": return .step(.goBack, label: "Going back")
        case "cmd+a", "command+a": return .step(.press(.selectAll), label: "Selecting")
        default: return .unsupported
        }
    }

    private func point(in command: JSON) -> CGPoint {
        func position(_ value: JSON?, from current: CGFloat, over length: CGFloat) -> CGFloat {
            let position = if let pixels = value?.number ?? value?["absolute"]?.number {
                pixels / length
            } else if let pixels = value?["relative"]?.number {
                current + pixels / length
            } else {
                current
            }
            return min(max(position, 0), 1)
        }
        return CGPoint(
            x: position(command["x"], from: pointer.x, over: size.width),
            y: position(command["y"], from: pointer.y, over: size.height)
        )
    }
}
