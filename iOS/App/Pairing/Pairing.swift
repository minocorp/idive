import Foundation
import Network

enum PairingFailure: Error {
    case noWiFi
    case localNetworkDenied
    case timedOut
}

/// Offers this app as a computer to pair with. The user accepts it in Settings, on the Developer Mode page.
final class Pairing: NSObject {
    private static let limit = Duration.seconds(240)

    private var isRejected = false

    func run() async throws -> Data {
        guard await Self.isOnWiFi else { throw PairingFailure.noWiFi }
        let host = PairingHost()
        let listener = try LocalListener()
        let service = NetService(
            domain: "local.",
            type: "_remotepairing-pairable-host._tcp.",
            name: host.advertisement.name,
            port: Int32(listener.port)
        )
        let hold = BackgroundHold(limit: Self.limit)
        defer {
            service.stop()
            hold.end()
        }
        isRejected = false
        service.delegate = self
        service.setTXTRecord(NetService.data(fromTXTRecord: host.advertisement.records.mapValues { Data($0.utf8) }))
        service.publish(options: .noAutoRename)

        let started = ContinuousClock.now
        while true {
            if let client = listener.acceptFromThisDevice() {
                return try await host.pair(with: client)
            }
            guard !isRejected else { throw PairingFailure.localNetworkDenied }
            guard started.duration(to: .now) < Self.limit else { throw PairingFailure.timedOut }
            hold.advance(to: started.duration(to: .now))
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private static var isOnWiFi: Bool {
        get async {
            for await path in NWPathMonitor(requiredInterfaceType: .wifi) {
                return path.status == .satisfied
            }
            return false
        }
    }
}

extension Pairing: @MainActor NetServiceDelegate {
    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        isRejected = true
    }
}
