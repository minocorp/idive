@preconcurrency import NetworkExtension

final class PacketTunnelProvider: NEPacketTunnelProvider, @unchecked Sendable {
    private let queue = DispatchQueue(label: "ai.minocorp.idive.route")
    private var expiry: DispatchWorkItem?

    override func startTunnel(options: [String: NSObject]? = nil) async throws {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: LoopbackRoute.phone)
        let ipv4 = NEIPv4Settings(addresses: [LoopbackRoute.computer], subnetMasks: [LoopbackRoute.onlyThisAddress])
        ipv4.includedRoutes = [
            NEIPv4Route(destinationAddress: LoopbackRoute.phone, subnetMask: LoopbackRoute.onlyThisAddress)
        ]
        settings.ipv4Settings = ipv4
        try await setTunnelNetworkSettings(settings)
        postponeExpiry()
        reflectPackets()
    }

    override func handleAppMessage(_ messageData: Data) async -> Data? {
        postponeExpiry()
        return nil
    }

    /// Ends the route by itself if the app was killed and can't.
    private func postponeExpiry() {
        queue.async { [self] in
            expiry?.cancel()
            let expiry = DispatchWorkItem { [weak self] in self?.cancelTunnelWithError(nil) }
            self.expiry = expiry
            queue.asyncAfter(deadline: .now() + (LoopbackRoute.expiry / .seconds(1)), execute: expiry)
        }
    }

    private func reflectPackets() {
        packetFlow.readPackets { [weak self] packets, families in
            guard let self else { return }
            let reflected = zip(packets, families).compactMap { packet, family in
                IPv4Packet(packet)?.reflected.map { ($0, family) }
            }
            packetFlow.writePackets(reflected.map(\.0), withProtocols: reflected.map(\.1))
            reflectPackets()
        }
    }
}
