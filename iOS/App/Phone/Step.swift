import CoreGraphics

nonisolated enum Step: Equatable, Sendable {
    enum Direction: String, CaseIterable, Sendable { case up, down, left, right }
    enum Distance: String, CaseIterable, Sendable { case short, page }

    case touch(from: CGPoint, to: CGPoint, Duration)
    case type(String, replacing: Bool, submitting: Bool)
    case press(Key)
    case open(app: String, url: String?)
    case wait(Duration)

    static func tap(_ point: CGPoint) -> Step { .touch(from: point, to: point, .milliseconds(50)) }
    static func hold(_ point: CGPoint) -> Step { .touch(from: point, to: point, .milliseconds(900)) }
    static let goBack = Step.touch(from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 0.7, y: 0.5), .milliseconds(200))

    static func drag(from start: CGPoint, to end: CGPoint) -> Step { .touch(from: start, to: end, .milliseconds(450)) }

    /// Shows what lies further in `direction`, so the finger moves the other way.
    static func scroll(_ direction: Direction, _ distance: Distance, around center: CGPoint) -> Step {
        let reach = distance == .page ? 0.6 : 0.25
        let isVertical = direction == .up || direction == .down
        let isForward = direction == .down || direction == .right
        let middle = min(max(isVertical ? center.y : center.x, 0.12 + reach / 2), 0.88 - reach / 2)
        let start = isForward ? middle + reach / 2 : middle - reach / 2
        let end = isForward ? middle - reach / 2 : middle + reach / 2
        return .touch(
            from: isVertical ? CGPoint(x: center.x, y: start) : CGPoint(x: start, y: center.y),
            to: isVertical ? CGPoint(x: center.x, y: end) : CGPoint(x: end, y: center.y),
            .milliseconds(300)
        )
    }
}

nonisolated extension Controls {
    func perform(_ step: Step) async throws {
        switch step {
        case .touch(let start, let end, let duration):
            try await touch(from: start, to: end, for: duration)
        case .type(let text, let replacing, let submitting):
            if replacing { try await press(.selectAll) }
            if !text.isEmpty { try await paste(text) } else if replacing { try await press(.delete) }
            if submitting {
                try await Task.sleep(for: .milliseconds(200))
                try await press(.enter)
            }
        case .press(let key):
            try await press(key)
        case .open(let app, let url):
            try await open(app, at: url)
        case .wait(let duration):
            try await Task.sleep(for: duration)
        }
    }
}
