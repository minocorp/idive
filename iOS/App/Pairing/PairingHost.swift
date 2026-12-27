import DeviceCore
import Foundation

nonisolated final class PairingHost {
    struct Advertisement: Decodable {
        let name: String
        let records: [String: String]
    }

    let advertisement: Advertisement
    private var host: OpaquePointer?

    init() {
        guard let host = dc_host_new() else { fatalError("DeviceCore could not start pairing.") }
        self.host = host
        let json = dc_host_advertisement(host)
        defer { dc_bytes_free(json) }
        guard let advertisement = try? JSONDecoder().decode(
            Advertisement.self,
            from: Data(bytes: json.start, count: json.count)
        ) else { fatalError("DeviceCore sent an unreadable advertisement.") }
        self.advertisement = advertisement
    }

    deinit {
        if let host { dc_host_free(host) }
    }

    func pair(with client: FileHandle) async throws -> Data {
        nonisolated(unsafe) let host = host.take()
        let socket = client.fileDescriptor
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { result in
                DispatchQueue.global(qos: .userInitiated).async {
                    var record = Bytes()
                    let code = dc_host_accept(host, socket, &record)
                    try? client.close()
                    if let failure = PhoneFailure(rawValue: code) {
                        result.resume(throwing: failure)
                    } else {
                        result.resume(returning: Data(bytes: record.start, count: record.count))
                        dc_bytes_free(record)
                    }
                }
            }
        } onCancel: {
            shutdown(socket, SHUT_RDWR)
        }
    }
}
