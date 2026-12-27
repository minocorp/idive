import CoreGraphics

/// Points run from 0 to 1 across and down the screen.
nonisolated protocol Controls: Sendable {
    var apps: [InstalledApp] { get async throws }
    var screen: Screen { get async throws }
    func touch(from start: CGPoint, to end: CGPoint, for duration: Duration) async throws
    func press(_ key: Key) async throws
    func paste(_ text: String) async throws
    func open(_ app: String, at url: String?) async throws
}

nonisolated enum PhoneFailure: Int32, Error {
    case lost = 1
    case interrupted
    case timedOut
    case refused
    case unpaired
    case locked
    case developerModeOff
    case invalid
}

nonisolated struct InstalledApp: Codable, Sendable, Equatable {
    let id: String
    let name: String
}

nonisolated enum Key: Sendable {
    case home
    case selectAll
    case delete
    case enter

    /// USB HID keyboard usages.
    var usage: UInt16 {
        switch self {
        case .home: 0x0B
        case .selectAll: 0x04
        case .delete: 0x2A
        case .enter: 0x28
        }
    }

    var needsCommand: Bool {
        switch self {
        case .home, .selectAll: true
        case .delete, .enter: false
        }
    }
}
