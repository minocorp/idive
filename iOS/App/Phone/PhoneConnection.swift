import Foundation

final class PhoneConnection {
    private static let usualPort: UInt16 = 49152

    private let phone = Phone()
    private let tunnel = LoopbackTunnel()
    private let support = DeveloperSupport()

    private var lastPort: UInt16 {
        get { (UserDefaults.standard.object(forKey: "controlPort") as? UInt16) ?? Self.usualPort }
        set { UserDefaults.standard.set(Int(newValue), forKey: "controlPort") }
    }

    func open(pairing: Data, progress: (String) -> Void) async throws -> Phone {
        progress("Connecting")
        try await tunnel.open()
        try await connect(pairing)
        if try await !phone.isControllable {
            progress("Setting up")
            try await support.install(on: phone)
            try await connect(pairing)
            guard try await phone.isControllable else { throw PhoneFailure.invalid }
        }
        return phone
    }

    func close() async {
        await phone.disconnect()
        tunnel.close()
    }

    func forget() async throws {
        await close()
        try await tunnel.remove()
    }

    private func connect(_ pairing: Data) async throws {
        let likelyPorts = lastPort == Self.usualPort ? [lastPort] : [lastPort, Self.usualPort]
        for port in likelyPorts {
            do {
                try await phone.connect(port: port, pairing: pairing)
                lastPort = port
                return
            } catch PhoneFailure.refused, PhoneFailure.timedOut, PhoneFailure.lost {
                continue
            }
        }
        let port = try await phone.findPort()
        try await phone.connect(port: port, pairing: pairing)
        lastPort = port
    }
}
