import AVFAudio
import Observation
import UIKit

@Observable
final class Dive {
    private static let longestSilence = Duration.seconds(120)

    private(set) var phase: DivePhase? { didSet { showIsland() } }
    private(set) var transcript = Transcript() { didSet { showIsland() } }
    var problem: Problem?

    private let settings: Settings
    private let connection = PhoneConnection()
    private let voice = Voice()
    private let island = Island()
    private var pilot: (any Pilot)?
    private var flight: Task<Void, Never>?
    private var silence: Task<Void, any Error>?

    init(settings: Settings) {
        self.settings = settings
    }

    func toggle() -> Bool {
        guard phase == nil else {
            stop()
            return true
        }
        guard settings.isReady, AVAudioApplication.shared.recordPermission == .granted else { return false }
        start()
        return true
    }

    func start() {
        guard flight == nil, settings.isReady else { return }
        transcript = Transcript()
        phase = .connecting("Connecting")
        flight = Task {
            do {
                try await fly()
            } catch is CancellationError {
            } catch {
                let problem = Problem(error)
                self.problem = problem
                if settings.speaksReplies { voice.say(problem.title) }
            }
            silence?.cancel()
            pilot = nil
            phase = nil
            await connection.close()
            await voice.finish()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            flight = nil
        }
    }

    func stop() {
        voice.stop()
        flight?.cancel()
    }

    func hear(_ words: String) { pilot?.hear(words) }

    func answer(approved: Bool) {
        guard case .asking = phase else { return }
        phase = .thinking("Thinking")
        pilot?.answer(approved: approved)
    }

    func resetPairing() async throws {
        stop()
        await flight?.value
        settings.savePairing(nil)
        try await connection.forget()
    }

    private func fly() async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw Problem("Microphone is off for iDive", "Turn it on in Settings under Privacy & Security.")
        }
        guard let pairing = Keychain[.pairing] else { throw PhoneFailure.unpaired }
        try configureSound()
        let pilot = try makePilot()
        self.pilot = pilot

        let opening = PhoneOpening {
            let time = BackgroundTime()
            defer { time.end() }
            return try await connection.open(pairing: pairing) { phase = .connecting($0) }
        }
        defer { opening.cancel() }
        try await withTaskCancellationHandler {
            try await pilot.fly(opening) { [weak self] in self?.handle($0) }
        } onCancel: {
            opening.cancel()
        }
    }

    private func handle(_ report: Report) {
        silence?.cancel()
        switch report {
        case .hearing(let words):
            voice.stop()
            transcript.hearing = words
            listen()
        case .heard(let words):
            transcript.add(words, by: .user)
            phase = .thinking("Thinking")
        case .working(let step):
            phase = .working(step)
        case .thinking:
            // A step takes a moment and thinking takes seconds, so its name stays long enough to read.
            if case .working(let step) = phase { phase = .thinking(step) }
        case .asking(let approval):
            phase = .asking(approval)
            endAfterSilence()
        case .said(let words):
            transcript.add(words, by: .iDive)
            if settings.speaksReplies { voice.say(words) }
            phase = .answered
            endAfterSilence()
        case .ignored:
            transcript.forgetNewestWords()
            listen()
        case .idle:
            listen()
        }
    }

    private func showIsland() {
        island.show(phase.map { DiveAttributes.ContentState(caption: transcript.latest, phase: $0) })
    }

    private func listen() {
        phase = .listening
        endAfterSilence()
    }

    private func endAfterSilence() {
        silence?.cancel()
        silence = Task {
            try await Task.sleep(for: Self.longestSilence)
            stop()
        }
    }

    private func configureSound() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: .whileDiving)
        try session.setActive(true)
    }

    private func makePilot() throws -> any Pilot {
        guard let ai = settings.ai, let credential = Keychain[ai.keychainItem] else {
            throw Problem("No AI is connected", "Connect one under AI in Settings.")
        }
        let key = String(decoding: credential, as: UTF8.self)
        switch ai {
        case .claude: return ModelPilot(model: Claude(key: key), ears: Ears())
        case .gemini: return ModelPilot(model: Gemini(key: key), ears: Ears())
        case .skydive: return try SkydivePilot(startCall: ChatGPTAccount(session: credential).startCall)
        }
    }
}

/// Keeps the app awake until the microphone does, when a dive starts from another app.
private final class BackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    init() {
        task = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() }
    }

    func end() {
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
