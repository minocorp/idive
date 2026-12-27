import Foundation
import Observation

enum AI: String, CaseIterable, Identifiable {
    case claude, gemini, skydive

    var id: Self { self }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .gemini: "Gemini"
        case .skydive: "Skydive"
        }
    }

    var keychainItem: Keychain.Item {
        switch self {
        case .claude: .claude
        case .gemini: .gemini
        case .skydive: .chatGPT
        }
    }
}

@Observable
final class Settings {
    private let defaults: UserDefaults

    private(set) var connected: Set<AI>
    private(set) var isPaired = Keychain[.pairing] != nil

    var chosenAI: AI { didSet { defaults.set(chosenAI.rawValue, forKey: "ai") } }
    var speaksReplies: Bool { didSet { defaults.set(speaksReplies, forKey: "speaksReplies") } }

    var ai: AI? { connected.contains(chosenAI) ? chosenAI : AI.allCases.first(where: connected.contains) }
    var isReady: Bool { isPaired && ai != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        connected = Set(AI.allCases.filter { Keychain[$0.keychainItem] != nil })
        chosenAI = defaults.string(forKey: "ai").flatMap(AI.init) ?? .claude
        speaksReplies = defaults.object(forKey: "speaksReplies") as? Bool ?? true
    }

    func connect(_ ai: AI, with credential: Data) {
        Keychain[ai.keychainItem] = credential
        connected.insert(ai)
        chosenAI = ai
    }

    func disconnect(_ ai: AI) {
        Keychain[ai.keychainItem] = nil
        connected.remove(ai)
    }

    func savePairing(_ record: Data?) {
        Keychain[.pairing] = record
        isPaired = record != nil
    }
}
