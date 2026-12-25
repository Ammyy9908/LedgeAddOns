import Foundation
import Security

/// The person's OpenRouter key, in their login Keychain. Never in settings, which are plain JSON on disk,
/// never logged, and never sent back to Ledge.
enum Keychain {
    private static let service = "app.ledge.openrouter-usage"

    nonisolated(unsafe) private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "api-key",
    ]

    /// Whether a key is saved, read without the key itself so macOS doesn't ask for access.
    static func hasKey() -> Bool {
        var attributes = query
        attributes[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(attributes as CFDictionary, nil) == errSecSuccess
    }

    static func key() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) -> Bool {
        let data = Data(key.utf8)
        let update = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecSuccess { return true }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        item[kSecAttrLabel as String] = "Ledge OpenRouter key"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// True when no key is left.
    static func remove() -> Bool {
        [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary))
    }
}
