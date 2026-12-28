import Foundation
import Security

/// The link to the user's sync server, with its key, in the Keychain of this phone only.
enum SyncKeychain {
    private static var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.captylo.ios",
            kSecAttrAccount as String: "word-sync",
        ]
    }

    static func read() -> String? {
        var result: CFTypeRef?
        let query = item.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ text: String) throws {
        delete()
        let values: [String: Any] = [
            kSecValueData as String: Data(text.utf8),
            // A take may end with the phone locked.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemAdd(item.merging(values) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    static func delete() {
        SecItemDelete(item as CFDictionary)
    }
}
