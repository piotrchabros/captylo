import Foundation

/// Calls the tools of one remote MCP server (Streamable HTTP), renewing the sign-in when needed.
/// Only reads: Captylo calls the listing and transcript tools and nothing else.
actor MCPClient {
    /// Waits while the server says "too many requests" (a first sync asks for many transcripts).
    private static let busyDelay: Duration = .seconds(20)
    private static let busyRetries = 6
    private static let protocolVersion = "2025-06-18"

    private let endpoint: URL
    private let session: URLSession
    private let signIn: MCPSignIn
    private var credential: MCPCredential
    /// Saves a renewed sign-in.
    private let save: @Sendable (MCPCredential) async -> Void
    private var sessionID: String?
    private var isReady = false
    private var nextID = 1

    init(endpoint: URL, credential: MCPCredential, session: URLSession = HTTP.uploadSession,
         save: @escaping @Sendable (MCPCredential) async -> Void) {
        self.endpoint = endpoint
        self.credential = credential
        self.session = session
        signIn = MCPSignIn()
        self.save = save
    }

    /// The tool's JSON answer.
    func call(_ tool: String, _ arguments: [String: JSONValue] = [:]) async throws -> JSONValue {
        if !isReady {
            _ = try await request("initialize", [
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": .object([:]),
                "clientInfo": .object(["name": .string("Captylo"), "version": .string("1")]),
            ])
            _ = try await send(["jsonrpc": .string("2.0"), "method": .string("notifications/initialized")])
            isReady = true
        }
        let result = try await request("tools/call", ["name": .string(tool), "arguments": .object(arguments)])
        guard let value = Self.toolValue(result) else { throw ConversationError.unreadable }
        return value
    }

    private func request(_ method: String, _ params: [String: JSONValue]) async throws -> JSONValue {
        let id = nextID
        nextID += 1
        let data = try await send(["jsonrpc": .string("2.0"), "id": .int(id), "method": .string(method), "params": .object(params)])
        guard let result = Self.message(in: data, id: id)?["result"] else { throw ConversationError.unreadable }
        return result
    }

    private func send(_ message: [String: JSONValue]) async throws -> Data {
        if credential.isExpired(at: .now) {
            try await renew()
        }
        var renewed = false
        var busy = 0
        while true {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
            if isReady {
                request.setValue(Self.protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
            }
            request.httpBody = try JSONEncoder().encode(JSONValue.object(message))
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw ConversationError.unreadable }
            switch http.statusCode {
            case 200..<300:
                sessionID = http.value(forHTTPHeaderField: "Mcp-Session-Id") ?? sessionID
                return data
            case 401 where !renewed:
                renewed = true
                try await renew()
            case 401, 403:
                throw ConversationError.signedOut
            case 429 where busy < Self.busyRetries:
                busy += 1
                try await Task.sleep(for: Self.busyDelay)
            default:
                throw ConversationError.server(http.statusCode)
            }
        }
    }

    private func renew() async throws {
        credential = try await signIn.refresh(credential)
        await save(credential)
    }

    // MARK: Pure

    /// The answer to `id`, from a JSON body or from the `data:` lines of an event stream.
    static func message(in data: Data, id: Int) -> JSONValue? {
        let decoder = JSONDecoder()
        if let value = try? decoder.decode(JSONValue.self, from: data) {
            return value
        }
        let text = String(decoding: data, as: UTF8.self).replacing("\r\n", with: "\n")
        for event in text.split(separator: "\n\n") {
            let payload = event.split(separator: "\n").filter { $0.hasPrefix("data:") }.map { $0.dropFirst(5) }.joined(separator: "\n")
            if let value = try? decoder.decode(JSONValue.self, from: Data(payload.utf8)), value["id"]?.intValue == id {
                return value
            }
        }
        return nil
    }

    /// What a tool answered: its structured content, or the JSON in its first text that holds some.
    static func toolValue(_ result: JSONValue) -> JSONValue? {
        guard result["isError"]?.boolValue != true else { return nil }
        if let structured = result["structuredContent"], structured.objectValue != nil {
            return structured
        }
        for item in result["content"]?.arrayValue ?? [] {
            if let text = item["text"]?.stringValue,
               let value = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)), value.objectValue != nil {
                return value
            }
        }
        return nil
    }
}
