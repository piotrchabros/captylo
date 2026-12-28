import CryptoKit
import Foundation

/// How a device reaches the user's sync server: its address, the access code the server knows and
/// the key it never sees. As a `captylo://sync` link it connects the next device (the QR code).
struct SyncLink: Sendable, Equatable {
    static let keyLength = 32

    var server: URL
    var accessCode: String
    var key: Data

    /// A first device: makes the key all the others will get from it.
    init(address: String, accessCode: String) throws {
        guard let server = Self.server(address) else { throw SyncError.badAddress }
        let code = accessCode.trimmingCharacters(in: .whitespacesAndNewlines)
        // It goes into an HTTP header.
        guard !code.isEmpty, code.count <= 500, code.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else { throw SyncError.unauthorized }
        self.server = server
        self.accessCode = code
        key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    /// The next device, from `text`.
    init(text: String) throws {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "captylo", parts.host?.lowercased() == "sync" else { throw SyncError.badCode }
        let values = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard let key = Data(base64Encoded: values["key"] ?? ""), key.count == Self.keyLength else { throw SyncError.badCode }
        try self.init(address: values["server"] ?? "", accessCode: values["code"] ?? "")
        self.key = key
    }

    /// Holds the key: only for the Keychain and the QR code.
    var text: String {
        var parts = URLComponents()
        parts.scheme = "captylo"
        parts.host = "sync"
        parts.queryItems = [
            URLQueryItem(name: "server", value: server.absoluteString),
            URLQueryItem(name: "code", value: accessCode),
            URLQueryItem(name: "key", value: key.base64EncodedString()),
        ]
        return parts.string ?? ""
    }

    /// "sync.example.com/captylo/" -> https://sync.example.com/captylo; https only.
    private static func server(_ address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let typed = URLComponents(string: text), typed.scheme?.lowercased() == "https",
              let host = typed.host?.lowercased(), host.contains("."), typed.user == nil else { return nil }
        var server = URLComponents()
        server.scheme = "https"
        server.host = host
        server.port = typed.port
        server.path = typed.path.hasSuffix("/") ? String(typed.path.dropLast()) : typed.path
        return server.url
    }
}
