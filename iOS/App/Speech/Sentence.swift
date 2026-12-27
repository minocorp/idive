import Foundation
import Speech

/// One sentence as one recognizer hears it.
nonisolated struct Sentence {
    private var settled = AttributedString()
    private var loose = AttributedString()

    var text: String {
        String((settled + loose).characters.drop { $0.isPunctuation || $0.isWhitespace })
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How sure the recognizer is of the settled words. A recognizer for another language is rarely sure.
    var confidence: Double {
        var sum = 0.0
        var count = 0
        for run in settled.runs {
            let length = settled[run.range].characters.count
            sum += (run.transcriptionConfidence ?? 0) * Double(length)
            count += length
        }
        return count == 0 ? 0 : sum / Double(count)
    }

    mutating func update(_ words: AttributedString, isFinal: Bool) {
        if isFinal {
            if let last = settled.characters.last, !last.isWhitespace, words.characters.first?.isWhitespace == false {
                settled += AttributedString(" ")
            }
            settled += words
            loose = AttributedString()
        } else {
            loose = words
        }
    }
}
