import Foundation
import Speech
import Testing
@testable import iDive

struct SentenceTests {
    private func words(_ text: String, confidence: Double) -> AttributedString {
        var words = AttributedString(text)
        words.transcriptionConfidence = confidence
        return words
    }

    @Test func `guesses are replaced and settled words are kept`() {
        var sentence = Sentence()
        sentence.update(AttributedString("지수"), isFinal: false)
        sentence.update(AttributedString("지수한테 "), isFinal: true)
        sentence.update(AttributedString("늦는다고"), isFinal: false)
        #expect(sentence.text == "지수한테 늦는다고")
    }

    @Test func `sentences are kept apart and noise before them is dropped`() {
        var sentence = Sentence()
        sentence.update(AttributedString("... 유튜브 틀어줘."), isFinal: true)
        sentence.update(AttributedString("내일 일정 추가해줘."), isFinal: true)
        #expect(sentence.text == "유튜브 틀어줘. 내일 일정 추가해줘.")
    }

    @Test func `the language that was spoken is the surer one`() {
        var korean = Sentence()
        var english = Sentence()
        korean.update(words("Wi-Fi 켜줘", confidence: 0.66), isFinal: true)
        english.update(words("So tell yourself why you kill Jewel", confidence: 0.31), isFinal: true)
        #expect(korean.confidence > english.confidence)
        #expect(Sentence().confidence == 0)
    }
}

struct QuietTests {
    @Test(arguments: [Float(0.0003), 0.004, 0.02])
    func `a voice stands out in a quiet room and in a loud one`(room: Float) {
        var quiet = Quiet()
        for _ in 0..<50 { _ = quiet.isVoice(room) }
        let heard = [room * 1.5, max(room * 8, 0.01), room].map { quiet.isVoice($0) }
        #expect(heard == [false, true, false])
    }
}

struct IPv4PacketTests {
    private func packet(from source: [UInt8], to destination: [UInt8]) -> Data {
        Data([0x45] + [UInt8](repeating: 0, count: 11) + source + destination + [1, 2, 3])
    }

    @Test func `packets to the phone come back from the computer's side`() {
        let sent = packet(from: [10, 7, 0, 2], to: [10, 7, 0, 1])
        #expect(IPv4Packet(sent)?.reflected == packet(from: [10, 7, 0, 1], to: [10, 7, 0, 2]))
    }

    @Test func `other packets are dropped`() {
        #expect(IPv4Packet(packet(from: [10, 7, 0, 2], to: [8, 8, 8, 8]))?.reflected == nil)
        #expect(IPv4Packet(Data([0x60, 0, 0])) == nil)
    }
}
