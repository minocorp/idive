import CryptoKit
import Foundation

/// The user's ChatGPT sign-in, through the same page Codex uses. OpenAI offers no official way in for other apps.
final class ChatGPTAccount {
    private struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var accountID: String
        var expiry: Date
    }

    private static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    private static let issuer = URL(string: "https://auth.openai.com/oauth/")!
    private static let calls = URL(string: "https://chatgpt.com/realtime/sd")!

    private var session: Session

    init(session: Data) throws {
        self.session = try JSONDecoder().decode(Session.self, from: session)
    }

    static func signIn(browse: (URL) async throws -> URL) async throws -> Data {
        let state = UUID().uuidString
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString()
        let page = issuer.appending(path: "authorize").appending(queryItems: [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: SignInRedirect.address),
            URLQueryItem(name: "scope", value: "openid profile email offline_access"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "id_token_add_organizations", value: "true"),
            URLQueryItem(name: "codex_cli_simplified_flow", value: "true"),
            URLQueryItem(name: "originator", value: "idive"),
        ])
        let link = try await SignInRedirect.relaying { try await browse(page) }
        guard let code = code(in: link, state: state) else { throw APIFailure(status: 401, message: "") }
        let reply = try await requestToken([
            "grant_type": "authorization_code",
            "code": .string(code),
            "redirect_uri": .string(SignInRedirect.address),
            "code_verifier": .string(verifier),
        ])
        guard let access = reply["access_token"]?.string,
              let refresh = reply["refresh_token"]?.string,
              let identity = reply["id_token"]?.string,
              let accountID = accountID(in: identity)
        else { throw APIFailure(status: 401, message: "") }
        return try JSONEncoder().encode(
            Session(accessToken: access, refreshToken: refresh, accountID: accountID, expiry: expiry(of: reply))
        )
    }

    func startCall(_ offer: String, _ context: String) async throws -> String {
        if session.expiry < .now.addingTimeInterval(60) { try await refresh() }
        let reply = try await WebAPI.post(
            [
                "session": [
                    "type": "skydive",
                    "computer": [
                        "platform": "macos",
                        "reasoning_effort": "low",
                        "command_extensions": ["hangup"],
                    ],
                    "context": .string(context),
                ],
                "transport": ["type": "webrtc", "dcid": 0, "sdp": .string(offer)],
            ],
            to: Self.calls,
            headers: [
                "Authorization": "Bearer \(session.accessToken)",
                "ChatGPT-Account-Id": session.accountID,
                "User-Agent": "iDive/1.0 (iOS) SkydiveEvents/1",
                "originator": "idive",
            ]
        )
        guard let answer = reply["transport"]?["sdp"]?.string else { throw APIFailure(status: 502, message: "") }
        return answer
    }

    private func refresh() async throws {
        let reply = try await Self.requestToken([
            "grant_type": "refresh_token",
            "refresh_token": .string(session.refreshToken),
        ])
        guard let access = reply["access_token"]?.string else { throw APIFailure(status: 401, message: "") }
        session.accessToken = access
        session.refreshToken = reply["refresh_token"]?.string ?? session.refreshToken
        session.expiry = Self.expiry(of: reply)
        Keychain[.chatGPT] = try JSONEncoder().encode(session)
    }

    private static func requestToken(_ fields: [String: JSON]) async throws -> JSON {
        try await WebAPI.post(
            JSON.object(fields).merging(["client_id": .string(clientID)]),
            to: issuer.appending(path: "token"),
            headers: [:]
        )
    }

    private static func expiry(of reply: JSON) -> Date {
        .now.addingTimeInterval(reply["expires_in"]?.number ?? 3600)
    }

    static func code(in link: URL, state: String) -> String? {
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.contains(URLQueryItem(name: "state", value: state)) else { return nil }
        return items.first { $0.name == "code" }?.value
    }

    static func accountID(in identityToken: String) -> String? {
        let parts = identityToken.split(separator: ".")
        guard parts.count == 3,
              let payload = Data(base64URLEncoded: String(parts[1])),
              let claims = try? JSONDecoder().decode(JSON.self, from: payload)
        else { return nil }
        return claims["https://api.openai.com/auth"]?["chatgpt_account_id"]?.string
    }
}

nonisolated extension Data {
    init?(base64URLEncoded text: String) {
        let standard = text.replacing("-", with: "+").replacing("_", with: "/")
        self.init(base64Encoded: standard + String(repeating: "=", count: (4 - standard.count % 4) % 4))
    }

    func base64URLEncodedString() -> String {
        base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
