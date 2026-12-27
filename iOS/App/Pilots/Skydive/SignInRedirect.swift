import Foundation
import Network

nonisolated struct SignInRedirect {
    static let address = "http://127.0.0.1:1455/auth/callback"
    private static let port: NWEndpoint.Port = 1455

    let state: String

    @concurrent func waitForCode(whenReady: @MainActor () -> Void) async throws -> String {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: Self.port)
        let listener = try NWListener(using: parameters)
        let (connections, continuation) = AsyncStream<NWConnection>.makeStream()
        let (states, stateContinuation) = AsyncThrowingStream<Void, any Error>.makeStream()
        listener.newConnectionHandler = { continuation.yield($0) }
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: stateContinuation.yield()
            case .failed(let error), .waiting(let error): stateContinuation.finish(throwing: error)
            default: break
            }
        }
        listener.start(queue: .global(qos: .userInitiated))
        defer { listener.cancel() }

        for try await _ in states { break }
        await whenReady()
        for await connection in connections {
            connection.start(queue: .global(qos: .userInitiated))
            guard let request = await connection.firstLine else { continue }
            let code = code(in: request)
            await connection.reply(code == nil ? "Sign-in didn’t work. Try again in iDive." : "Signed in. Return to iDive.")
            if let code { return code }
        }
        throw CancellationError()
    }

    func code(in requestLine: String) -> String? {
        let parts = requestLine.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET",
              let url = URLComponents(string: String(parts[1])), url.path == "/auth/callback",
              let items = url.queryItems, items.contains(URLQueryItem(name: "state", value: state))
        else { return nil }
        return items.first { $0.name == "code" }?.value
    }
}

nonisolated private extension NWConnection {
    var firstLine: String? {
        get async {
            await withCheckedContinuation { line in
                receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                    let request = data.map { String(decoding: $0, as: UTF8.self) }
                    line.resume(returning: request?.split(separator: "\r\n").first.map(String.init))
                }
            }
        }
    }

    func reply(_ text: String) async {
        let page = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nConnection: close\r\n\r\n\(text)"
        await withCheckedContinuation { sent in
            send(content: Data(page.utf8), completion: .contentProcessed { _ in sent.resume() })
        }
        cancel()
    }
}
