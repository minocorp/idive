import Foundation

/// Apple's image that lets a computer see and touch an iPhone. Xcode installs the same one.
nonisolated struct DeveloperSupport {
    private static let source = URL(
        string: "https://raw.githubusercontent.com/doronz88/DeveloperDiskImage/03e4af735b4aed4139404f1ca3ad708033abca5a/PersonalizedImages/Xcode_iOS_DDI_Personalized/"
    )!
    private static let files = [
        "BuildManifest.plist", "Image.dmg", "Image.dmg.trustcache", "Image.dmg.cryptex_info", "Image.dmg.root_hash",
    ]
    private static let signingService = URL(string: "https://gs.apple.com/TSS/controller?action=2")!

    @concurrent func install(on phone: Phone) async throws {
        let directory = try await download()
        defer { try? FileManager.default.removeItem(at: directory) }
        let request = try await phone.supportTicketRequest(for: directory)
        if !request.isEmpty {
            try await phone.installSupport(from: directory, ticket: sign(request))
        }
    }

    private func download() async throws -> URL {
        let directory = URL.cachesDirectory.appending(path: "DeveloperSupport", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in Self.files {
            let (data, response) = try await URLSession.shared.data(from: Self.source.appending(path: name))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            try data.write(to: directory.appending(path: name))
        }
        return directory
    }

    private func sign(_ request: Data) async throws -> Data {
        var urlRequest = URLRequest(url: Self.signingService)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("InetURL/1.0", forHTTPHeaderField: "User-Agent")
        urlRequest.httpBody = request
        let (data, _) = try await URLSession.shared.data(for: urlRequest)
        let marker = Data("REQUEST_STRING=".utf8)
        guard let start = data.range(of: marker)?.upperBound,
              let reply = try PropertyListSerialization.propertyList(from: data[start...], format: nil) as? [String: Any],
              let ticket = reply["Cryptex1,Ticket"] as? Data
        else { throw URLError(.cannotParseResponse) }
        return ticket
    }
}
