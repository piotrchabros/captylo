import Foundation

/// A sign-in to one MCP server, kept as JSON in the Keychain.
struct MCPCredential: Codable, Sendable, Equatable {
    var clientID: String
    var tokenEndpoint: URL
    /// The server the tokens are for (RFC 8707).
    var resource: String
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date?

    /// True a minute early, so a token does not run out on its way.
    func isExpired(at now: Date) -> Bool {
        expiresAt.map { $0 <= now.addingTimeInterval(60) } ?? false
    }
}
