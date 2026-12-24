import Foundation
import Security

/// The user's own key for the AI that changes a text's style, in the Keychain of this phone (no
/// iCloud sync, no backup to another phone). The App Group is also a Keychain access group, so
/// the app writes the key and the keyboard reads it.
enum AIKey {
    private static let service = "com.captylo.ios"
    private static let account = "ai"

    struct Failure: LocalizedError {
        let status: OSStatus

        var errorDescription: String? {
            String(localized: "Nie udało się zapisać klucza w pęku kluczy (kod \(String(status))).")
        }
    }

    private static var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: SharedSession.appGroup,
        ]
    }

    /// nil when there is none or the Keychain does not answer.
    static func read() -> String? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return cleaned(String(decoding: data, as: UTF8.self))
    }

    static func save(_ key: String) throws {
        let values: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func delete() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    /// A pasted key without the spaces and line breaks around it; nil when it cannot be a key
    /// (empty, or with characters an HTTP header cannot carry).
    static func cleaned(_ pasted: String) -> String? {
        let key = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.count <= 500, key.allSatisfy({ $0.isASCII && !$0.isWhitespace && !$0.isNewline }) else { return nil }
        return key
    }
}
