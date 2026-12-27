import CoreGraphics
import Foundation

nonisolated struct DiveLog {
    private static let longest = 80

    private var lines: [String] = []

    func text(positions grid: CGSize) -> String {
        """
        It is \(Date.now.formatted(date: .complete, time: .shortened)). Positions on the picture go from 0, 0 at the \
        top left to \(Int(grid.width)), \(Int(grid.height)) at the bottom right.

        \(lines.suffix(Self.longest).joined(separator: "\n"))
        """
    }

    mutating func heard(_ words: String) { lines.append("User: \(words)") }
    mutating func said(_ words: String) { lines.append("You: \(words)") }
    mutating func did(_ call: Response.Call) { lines.append("Done: \(call.name) \(call.input.text)") }
    mutating func failed(_ call: Response.Call, _ reason: String) {
        lines.append("Failed: \(call.name) \(call.input.text) (\(reason))")
    }
    mutating func asked(_ approval: Approval) { lines.append("You asked for approval: \(approval.question)") }
    mutating func answered(approved: Bool) { lines.append(approved ? "User approved it." : "User refused it.") }
}
