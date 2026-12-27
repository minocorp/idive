import CoreGraphics
import Foundation

/// A model that looks at the screen and picks the next steps. It remembers nothing between calls.
nonisolated protocol VisionModel: Sendable {
    /// What the model counts positions in, for a picture of the given size.
    func grid(for size: CGSize) -> CGSize
    /// Gets everything ready that would slow down the first response.
    func warmUp(_ role: Role) async throws
    func respond(to log: String, seeing screen: Screen, as role: Role) async throws -> Response
}

/// The part of a request that stays the same for a whole dive.
nonisolated struct Role: Sendable {
    let instructions: String
    let tools: [Tool]
}

nonisolated struct Response: Sendable, Equatable {
    struct Call: Sendable, Equatable {
        let name: String
        let input: JSON
    }

    let words: String
    let calls: [Call]
}

nonisolated struct Tool: Sendable {
    let name: String
    let description: String
    let schema: JSON
}
