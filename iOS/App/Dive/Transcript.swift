import Foundation

struct Transcript: Equatable {
    struct Line: Identifiable, Equatable {
        enum Speaker { case user, iDive }

        let id = UUID()
        let speaker: Speaker
        let words: String
    }

    private(set) var lines: [Line] = []
    /// What the user is saying right now.
    var hearing = ""

    var latest: String { hearing.isEmpty ? lines.last?.words ?? "" : hearing }

    mutating func add(_ words: String, by speaker: Line.Speaker) {
        lines.append(Line(speaker: speaker, words: words))
        hearing = ""
    }

    mutating func forgetNewestWords() {
        if lines.last?.speaker == .user { lines.removeLast() }
    }
}
