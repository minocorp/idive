import Foundation

nonisolated struct APIFailure: Error, Equatable {
    let status: Int
    let message: String

    var isKeyRejected: Bool { status == 401 || status == 403 }
    fileprivate var isTemporary: Bool { status == 429 || status >= 500 }
}

nonisolated enum WebAPI {
    private static let pausesBeforeRetrying: [Duration] = [.milliseconds(500), .seconds(2)]

    static func get(_ url: URL, headers: [String: String]) async throws -> JSON {
        try await send(URLRequest(url: url, timeoutInterval: 15), headers: headers)
    }

    static func post(_ body: JSON, to url: URL, headers: [String: String]) async throws -> JSON {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for pause in pausesBeforeRetrying {
            do {
                return try await send(request, headers: headers)
            } catch let failure as APIFailure where failure.isTemporary {
                try await Task.sleep(for: pause)
            } catch let error as URLError where error.code == .networkConnectionLost {
                try await Task.sleep(for: pause)
            }
        }
        return try await send(request, headers: headers)
    }

    private static func send(_ request: URLRequest, headers: [String: String]) async throws -> JSON {
        var request = request
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONDecoder().decode(JSON.self, from: data)
        guard (200..<300).contains(status), let json else {
            throw APIFailure(status: status, message: json?["error"]?["message"]?.string ?? "")
        }
        return json
    }
}
