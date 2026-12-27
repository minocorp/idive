import Foundation

/// iOS lets a paired computer control the iPhone, but not from the iPhone itself.
/// Packets sent to `phone` come back as if `computer` had sent them.
nonisolated enum LoopbackRoute {
    static let phone = "10.7.0.1"
    static let computer = "10.7.0.2"
    static let onlyThisAddress = "255.255.255.255"
    static let keepAliveInterval = Duration.seconds(60)
    static let expiry = Duration.seconds(300)
}
