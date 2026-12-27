import Foundation
import Security

nonisolated enum Keychain {
    enum Item: String {
        case pairing = "pairing.record"
        case claude = "api.anthropic"
        case gemini = "api.gemini"
        case chatGPT = "chatgpt.session"
    }

    static subscript(item: Item) -> Data? {
        get {
            var query = query(for: item)
            query[kSecReturnData] = true
            var result: CFTypeRef?
            SecItemCopyMatching(query as CFDictionary, &result)
            return result as? Data
        }
        set {
            SecItemDelete(query(for: item) as CFDictionary)
            guard let newValue else { return }
            var attributes = query(for: item)
            attributes[kSecValueData] = newValue
            attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            SecItemAdd(attributes as CFDictionary, nil)
        }
    }

    private static func query(for item: Item) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "ai.minocorp.idive.vault",
            kSecAttrAccount: item.rawValue,
        ]
    }
}
