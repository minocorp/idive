import Foundation
@preconcurrency import NetworkExtension

final class LoopbackTunnel {
    private static let startLimit = Duration.seconds(12)

    private var manager: NETunnelProviderManager?
    private var keepAlive: Task<Void, Never>?

    func open() async throws {
        let manager = try await loadManager()
        self.manager = manager
        guard let session = manager.connection as? NETunnelProviderSession else { throw PhoneFailure.lost }
        if session.status != .connected {
            try session.startTunnel()
            try await waitUntilConnected(session)
        }
        keepAlive = Task {
            while (try? await Task.sleep(for: LoopbackRoute.keepAliveInterval)) != nil {
                try? session.sendProviderMessage(Data())
            }
        }
    }

    func close() {
        keepAlive?.cancel()
        manager?.connection.stopVPNTunnel()
    }

    func remove() async throws {
        try await existingManager()?.removeFromPreferences()
        manager = nil
    }

    private func waitUntilConnected(_ session: NETunnelProviderSession) async throws {
        let deadline = ContinuousClock.now + Self.startLimit
        while session.status != .connected {
            guard ContinuousClock.now < deadline else { throw PhoneFailure.timedOut }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func loadManager() async throws -> NETunnelProviderManager {
        let manager = try await existingManager() ?? NETunnelProviderManager()
        if !manager.isEnabled || manager.protocolConfiguration == nil {
            let configuration = NETunnelProviderProtocol()
            configuration.providerBundleIdentifier = "\(Bundle.main.bundleIdentifier!).route"
            configuration.serverAddress = "This iPhone"
            manager.protocolConfiguration = configuration
            manager.localizedDescription = "iDive"
            manager.isEnabled = true
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
        }
        return manager
    }

    private func existingManager() async throws -> NETunnelProviderManager? {
        try await NETunnelProviderManager.loadAllFromPreferences().first
    }
}
