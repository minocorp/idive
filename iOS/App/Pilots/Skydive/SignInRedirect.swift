import Foundation
import Network

/// OpenAI returns from its sign-in page to a web address on this device. The sign-in window closes only for a link to
/// iDive, so this turns the one into the other.
nonisolated enum SignInRedirect {
    static let address = "http://127.0.0.1:1455/auth/callback"
    static let scheme = "idive"
    private static let port: NWEndpoint.Port = 1455

    static func relaying<Value>(during work: () async throws -> Value) async rethrows -> Value {
        let relay = Task {
            while !Task.isCancelled {
                await listen()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { relay.cancel() }
        return try await work()
    }

    /// Returns when iOS closes the port, as it may while iDive is in the background.
    @concurrent private static func listen() async {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters) else { return }
        let (open, continuation) = AsyncStream<Never>.makeStream()
        listener.newConnectionHandler = { $0.relay() }
        listener.stateUpdateHandler = { state in
            switch state {
            case .failed, .waiting: continuation.finish()
            default: break
            }
        }
        listener.start(queue: .global(qos: .userInitiated))
        defer { listener.cancel() }
        for await _ in open {}
    }

    static func link(for request: String) -> String? {
        let parts = request.prefix { $0 != "\r\n" }.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET",
              let url = URLComponents(string: String(parts[1])), url.path == "/auth/callback",
              let query = url.percentEncodedQuery
        else { return nil }
        return "\(scheme)://sign-in?\(query)"
    }
}

nonisolated private extension NWConnection {
    func relay() {
        start(queue: .global(qos: .userInitiated))
        receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
            let link = data.flatMap { SignInRedirect.link(for: String(decoding: $0, as: UTF8.self)) }
            let status = link.map { "302 Found\r\nLocation: \($0)" } ?? "404 Not Found"
            let reply = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            self.send(content: Data(reply.utf8), completion: .contentProcessed { _ in self.cancel() })
        }
    }
}
