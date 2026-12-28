import Foundation

/// A service Captylo reads the user's recorded conversations from, over MCP. The sign-in itself
/// (`MCPCredential`) lives in the Keychain under `keychainAccount`.
struct ConversationConnection: Codable, Sendable, Equatable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case pocket
        /// A Cal.diy calendar with its notetaker, on the user's own address.
        case calendar
    }

    /// The server and the account on it, so a second sign-in to the same account replaces the first.
    var id: String
    var kind: Kind
    var endpoint: URL
    /// The name the service signs the user's own words with.
    var ownName: String
    /// The end of the last complete sync.
    var syncedAt: Date?

    var keychainAccount: String { "mcp-\(id)" }

    /// "Pocket" or the calendar's address.
    var title: String {
        switch kind {
        case .pocket: "Pocket"
        case .calendar: endpoint.host() ?? id
        }
    }

    static let pocketEndpoint = URL(string: "https://public.heypocketai.com/mcp")!

    /// "cal.example.com", "https://cal.example.com/me" -> the calendar's MCP address; https only.
    static func calendarEndpoint(_ address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let typed = URLComponents(string: text), typed.scheme?.lowercased() == "https",
              let host = typed.host?.lowercased(), host.contains("."), typed.user == nil else { return nil }
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = host
        endpoint.port = typed.port
        endpoint.path = "/api/mcp"
        return endpoint.url
    }
}
