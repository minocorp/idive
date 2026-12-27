import AVFAudio
import NaturalLanguage

extension AVAudioSession.CategoryOptions {
    static let whileDiving: Self = [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
}

final class Voice {
    private let synthesizer = AVSpeechSynthesizer()

    func say(_ words: String) {
        stop()
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = Self.bestVoice(for: words)
        synthesizer.speak(utterance)
    }

    func finish() async {
        while synthesizer.isSpeaking { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private static func bestVoice(for words: String) -> AVSpeechSynthesisVoice? {
        guard let language = NLLanguageRecognizer.dominantLanguage(for: words)?.rawValue else { return nil }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
    }
}
