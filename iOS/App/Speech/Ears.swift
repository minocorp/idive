import Accelerate
import AVFAudio
import Speech

enum HearingFailure: Error {
    case languageUnsupported
}

/// Recognizes speech in the languages the iPhone is set to and keeps the one that fits.
final class Ears: Hearing {
    private static let mostLanguages = 2
    private static let pause = Duration.milliseconds(300)
    private static let end = Duration.milliseconds(800)
    /// Recognizers deliver words about once a second.
    private static let wordDelay = Duration.milliseconds(1300)
    /// Words that come without a noticed voice mean the room is too loud to notice one.
    private static let unnoticedVoice = Duration.milliseconds(700)
    /// Noise can hide the quiet after a sentence, so a while without new words ends it too.
    private static let endInNoise = Duration.milliseconds(2000)

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var tasks: [Task<Void, any Error>] = []

    private var sentences: [Sentence] = []
    private var isSettled = true
    private var voiceAt = ContinuousClock.now
    private var wordsAt = ContinuousClock.now

    /// Which recognizer understood the last sentence.
    private var language: Int {
        get { min(UserDefaults.standard.integer(forKey: "spokenLanguage"), sentences.count - 1) }
        set { UserDefaults.standard.set(newValue, forKey: "spokenLanguage") }
    }
    private var text: String { sentences[language].text }
    private var quiet: Duration { voiceAt.duration(to: .now) }
    private var isStuck: Bool { !text.isEmpty && wordsAt.duration(to: .now) >= Self.endInNoise }

    func open(_ report: @escaping (Heard) -> Void) async throws {
        let recognizers = await Self.recognizers()
        guard !recognizers.isEmpty else { throw HearingFailure.languageUnsupported }
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: recognizers) {
            try await installation.downloadAndInstall()
        }
        sentences = recognizers.map { _ in Sentence() }
        let analyzer = SpeechAnalyzer(modules: recognizers)
        self.analyzer = analyzer
        let converter = try await AnalyzerInputConverter.converter(compatibleWith: recognizers)
        let (sound, soundInput) = AsyncStream<AnalyzerInput>.makeStream()
        let (loudness, loudnessInput) = AsyncStream<Float>.makeStream()
        try await analyzer.start(inputSequence: sound)

        try engine.inputNode.setVoiceProcessingEnabled(true)
        engine.inputNode.voiceProcessingOtherAudioDuckingConfiguration = .init(
            enableAdvancedDucking: false,
            duckingLevel: .min
        )
        try Self.start(engine, converter, soundInput, loudnessInput)

        tasks = recognizers.enumerated().map { index, recognizer in
            Task {
                for try await result in recognizer.results {
                    let before = text
                    sentences[index].update(result.text, isFinal: result.isFinal)
                    if text != before { newWords(report) }
                }
            }
        }
        tasks.append(Task {
            var quiet = Quiet()
            for await loudness in loudness { try await noticed(voice: quiet.isVoice(loudness), report) }
        })
        tasks += [.AVAudioEngineConfigurationChange, AVAudioSession.interruptionNotification].map { name in
            Task { [engine] in
                for await _ in NotificationCenter.default.notifications(named: name).map({ _ in }) {
                    try? Self.start(engine, converter, soundInput, loudnessInput)
                }
            }
        }
    }

    func close() {
        tasks.forEach { $0.cancel() }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        Task { [analyzer] in await analyzer?.cancelAndFinishNow() }
    }

    private static func recognizers() async -> [SpeechTranscriber] {
        var locales: [Locale] = []
        for identifier in Locale.preferredLanguages {
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: identifier)),
                  !locales.contains(where: { $0.language.languageCode == locale.language.languageCode })
            else { continue }
            locales.append(locale)
        }
        return locales.prefix(mostLanguages).map {
            SpeechTranscriber(
                locale: $0,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults, .fastResults],
                attributeOptions: [.transcriptionConfidence]
            )
        }
    }

    private nonisolated static func start(
        _ engine: AVAudioEngine,
        _ converter: AnalyzerInputConverter,
        _ sound: AsyncStream<AnalyzerInput>.Continuation,
        _ loudness: AsyncStream<Float>.Continuation
    ) throws {
        nonisolated(unsafe) let converter = converter
        engine.inputNode.removeTap(onBus: 0)
        try engine.inputNode.installAudioTap(onBus: 0, bufferSize: 4800, format: nil) { buffer, time in
            let buffer = AVAudioPCMBuffer(copying: buffer)
            for input in (try? converter.convert(buffer, at: time)) ?? [] { sound.yield(input) }
            if let samples = buffer.floatChannelData?[0] {
                var level: Float = 0
                vDSP_rmsqv(samples, 1, &level, vDSP_Length(buffer.frameLength))
                loudness.yield(level)
            }
        }
        try engine.start()
    }

    private func newWords(_ report: (Heard) -> Void) {
        if quiet > Self.wordDelay { voiceAt = .now + Self.unnoticedVoice }
        wordsAt = .now
        isSettled = false
        if !text.isEmpty { report(.words(text)) }
    }

    private func noticed(voice isVoice: Bool, _ report: (Heard) -> Void) async throws {
        if isVoice {
            voiceAt = .now
            isSettled = false
        }
        if !isSettled, quiet >= Self.pause || isStuck {
            try await settle()
            isSettled = true
            guard !text.isEmpty else { return }
            report(.words(text))
            report(.pause(text))
        }
        if !text.isEmpty, quiet >= Self.end || isStuck {
            report(.sentence(text))
            sentences = sentences.map { _ in Sentence() }
        }
    }

    /// Makes every recognizer commit to what it heard, then listens to the surest one.
    private func settle() async throws {
        try await analyzer?.finalize(through: nil)
        try await Task.sleep(for: .milliseconds(30))
        guard let surest = sentences.indices.max(by: { sentences[$0].confidence < sentences[$1].confidence }) else { return }
        if !sentences[surest].text.isEmpty { language = surest }
    }
}
