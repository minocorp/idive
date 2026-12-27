import Foundation

struct Problem: LocalizedError, Equatable {
    let title: String
    let advice: String

    var errorDescription: String? { title }
    var recoverySuggestion: String? { advice }

    init(_ title: String, _ advice: String) {
        self.title = title
        self.advice = advice
    }

    init(_ error: any Error) {
        self = switch error {
        case let problem as Problem: problem
        case let failure as PhoneFailure: Problem(failure)
        case let failure as PairingFailure: Problem(failure)
        case let failure as APIFailure: Problem(failure)
        case HearingFailure.languageUnsupported:
            Problem("This language isn’t supported", "Add a language iDive knows in Settings under General, Language & Region.")
        case is URLError: Problem("No connection", "Check your internet connection and try again.")
        default: Problem("Something went wrong", error.localizedDescription)
        }
    }

    private init(_ failure: PhoneFailure) {
        self = switch failure {
        case .refused:
            Problem("This iPhone can’t be controlled right now", "iOS allows it only on Wi-Fi. Connect to Wi-Fi and try again.")
        case .unpaired:
            Problem("Pairing expired", "Reset pairing in Settings, then pair this iPhone again.")
        case .locked: Problem("This iPhone is locked", "Unlock it and try again.")
        case .developerModeOff:
            Problem("Developer Mode is off", "Turn it on in Settings under Privacy & Security.")
        case .lost, .timedOut, .interrupted, .invalid:
            Problem("Lost control of this iPhone", "Start again. If it keeps happening, restart the iPhone.")
        }
    }

    private init(_ failure: PairingFailure) {
        self = switch failure {
        case .noWiFi: Problem("Wi-Fi is needed to pair", "Connect to a Wi-Fi network and try again.")
        case .localNetworkDenied:
            Problem("Local Network is off for iDive", "Turn it on in Settings under Privacy & Security.")
        case .timedOut: Problem("Pairing took too long", "Try again and choose iDive in Settings within four minutes.")
        }
    }

    private init(_ failure: APIFailure) {
        self = if failure.isKeyRejected {
            Problem("Your AI turned iDive away", "Check your key or sign-in under AI in Settings.")
        } else if failure.status == 429 {
            Problem("Your AI’s limit is used up", "Wait a while, or choose another AI in Settings.")
        } else {
            Problem("Your AI isn’t responding", failure.message.isEmpty ? "Try again in a moment." : failure.message)
        }
    }
}
