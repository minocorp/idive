import ActivityKit

nonisolated enum DivePhase: Codable, Hashable {
    case connecting(String)
    case listening
    case thinking(String)
    case working(String)
    case asking(Approval)
    /// Listening again, with an answer to read.
    case answered
}

nonisolated struct Approval: Codable, Hashable {
    let question: String
    let detail: String
}

nonisolated struct DiveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var caption: String
        var phase: DivePhase
    }
}
