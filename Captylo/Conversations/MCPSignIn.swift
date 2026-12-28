import CryptoKit
import Foundation

/// OAuth for MCP servers: finds the server's sign-in from its metadata (RFC 9728, RFC 8414),
/// registers Captylo there (RFC 7591) and trades the browser's code for tokens with PKCE.
struct MCPSignIn: Sendable {
    /// Minutes the user has to finish in the browser.
    static let timeout: Duration = .seconds(300)

    struct Server: Sendable, Equatable {
        var resource: URL
        var authorizationEndpoint: URL
        var tokenEndpoint: URL
        var registrationEndpoint: URL
    }

    var session: URLSession = HTTP.accountSession

    /// - Parameter open: shows the sign-in page in the browser.
    func signIn(to endpoint: URL, scope: String, open: @Sendable (URL) async -> Void) async throws -> MCPCredential {
        let server = try await discover(endpoint)
        let callback = try LoopbackCallback()
        defer { callback.stop() }
        let redirect = try await callback.start()
        let clientID = try await register(at: server.registrationEndpoint, redirect: redirect)
        let verifier = Self.randomToken()
        let state = Self.randomToken()
        guard let page = Self.authorizationURL(server, clientID: clientID, redirect: redirect, scope: scope, state: state, verifier: verifier) else {
            throw ConversationError.notSupported
        }
        await open(page)
        let code = try await callback.code(state: state, timeout: Self.timeout)
        return try await tokens(
            ["grant_type": "authorization_code", "code": code, "redirect_uri": redirect.absoluteString, "code_verifier": verifier],
            credential: MCPCredential(clientID: clientID, tokenEndpoint: server.tokenEndpoint, resource: server.resource.absoluteString, accessToken: "")
        )
    }

    func refresh(_ credential: MCPCredential) async throws -> MCPCredential {
        guard let refreshToken = credential.refreshToken else { throw ConversationError.signedOut }
        return try await tokens(["grant_type": "refresh_token", "refresh_token": refreshToken], credential: credential)
    }

    // MARK: Steps

    func discover(_ endpoint: URL) async throws -> Server {
        struct Resource: Decodable {
            let resource: URL
            let authorization_servers: [URL]
        }
        struct Issuer: Decodable {
            let authorization_endpoint: URL
            let token_endpoint: URL
            let registration_endpoint: URL?
        }
        let resource: Resource = try await metadata("oauth-protected-resource", of: endpoint)
        guard let issuer = resource.authorization_servers.first else { throw ConversationError.notSupported }
        let found: Issuer = try await metadata("oauth-authorization-server", of: issuer)
        guard let registration = found.registration_endpoint else { throw ConversationError.notSupported }
        let server = Server(resource: resource.resource, authorizationEndpoint: found.authorization_endpoint,
                            tokenEndpoint: found.token_endpoint, registrationEndpoint: registration)
        // Codes and tokens never travel in the open, whatever the metadata says.
        guard [server.resource, server.authorizationEndpoint, server.tokenEndpoint, server.registrationEndpoint]
            .allSatisfy({ $0.scheme?.lowercased() == "https" }) else { throw ConversationError.notSupported }
        return server
    }

    /// The well-known file for `url`: the one for its path first, then the one of the whole host.
    private func metadata<Value: Decodable>(_ name: String, of url: URL) async throws -> Value {
        let path = url.path()
        let paths = path.isEmpty || path == "/" ? [""] : [path, ""]
        for path in paths {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { continue }
            components.path = "/.well-known/\(name)\(path)"
            components.query = nil
            guard let file = components.url else { continue }
            let (data, response) = try await session.data(from: file)
            if (response as? HTTPURLResponse)?.statusCode == 200, let value = try? JSONDecoder().decode(Value.self, from: data) {
                return value
            }
        }
        throw ConversationError.notSupported
    }

    private func register(at endpoint: URL, redirect: URL) async throws -> String {
        struct Body: Encodable {
            let client_name = "Captylo"
            let redirect_uris: [String]
            let grant_types = ["authorization_code", "refresh_token"]
            let response_types = ["code"]
            let token_endpoint_auth_method = "none"
        }
        struct Reply: Decodable {
            let client_id: String
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(redirect_uris: [redirect.absoluteString]))
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard 200..<300 ~= status else { throw ConversationError.server(status) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw ConversationError.unreadable }
        return reply.client_id
    }

    private func tokens(_ fields: [String: String], credential: MCPCredential) async throws -> MCPCredential {
        struct Reply: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Double?
        }
        var fields = fields
        fields["client_id"] = credential.clientID
        fields["resource"] = credential.resource
        var request = URLRequest(url: credential.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.form(fields)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // 400 and 401 are the server's "this code or token is no good".
        if status == 400 || status == 401 { throw ConversationError.signedOut }
        guard 200..<300 ~= status else { throw ConversationError.server(status) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw ConversationError.unreadable }
        var credential = credential
        credential.accessToken = reply.access_token
        credential.refreshToken = reply.refresh_token ?? credential.refreshToken
        credential.expiresAt = reply.expires_in.map { Date.now.addingTimeInterval($0) }
        return credential
    }

    // MARK: Pure

    static func authorizationURL(_ server: Server, clientID: String, redirect: URL, scope: String, state: String, verifier: String) -> URL? {
        guard var components = URLComponents(url: server.authorizationEndpoint, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = (components.queryItems ?? []) + [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect.absoluteString),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "resource", value: server.resource.absoluteString),
        ]
        return components.url
    }

    static func challenge(_ verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func form(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let pairs = fields.sorted { $0.key < $1.key }.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }
        return Data(pairs.joined(separator: "&").utf8)
    }

    private static func randomToken() -> String {
        base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
