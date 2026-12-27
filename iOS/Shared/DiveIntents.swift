import AppIntents

/// The widget extension offers these intents, but the system runs them in the app, which fills this in.
enum DiveRemote {
    /// Returns false when the app has to be open first, to finish setup or allow the microphone.
    static var toggle: @MainActor () -> Bool = { false }
    static var stop: @MainActor () -> Void = {}
    static var answer: @MainActor (_ approved: Bool) -> Void = { _ in }
}

struct ToggleDiveIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or Stop iDive"
    static let description = IntentDescription("Tell this iPhone what to do, from any app.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    func perform() async throws -> some IntentResult {
        if await !DiveRemote.toggle() {
            try await continueInForeground(alwaysConfirm: false)
        }
        return .result()
    }
}

struct StopDiveIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop iDive"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await DiveRemote.stop()
        return .result()
    }
}

struct AnswerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Answer iDive"
    static let isDiscoverable = false

    @Parameter(title: "Approved") var approved: Bool

    init() {}

    init(approved: Bool) {
        self.approved = approved
    }

    func perform() async throws -> some IntentResult {
        await DiveRemote.answer(approved)
        return .result()
    }
}
