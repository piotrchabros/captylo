import Foundation

/// The requests that change a text's style in the cloud, and what the answers mean. No networking
/// here, so it is tested without one; `TextRewriter` and the app's key check send them. The Mac's
/// `OpenRouterClient` is not reused: it brings the Mac's modes and account along.
enum StyleService {
    /// Picked on 2026-12-24 from three on 21 short texts (docs/architecture.md, "Text style").
    static let model = "google/gemini-3.1-flash-lite"
    /// Where the user makes a key (the same page as on the Mac).
    static let keysURL = URL(string: "https://openrouter.ai/settings/keys")!
    private static let baseURL = URL(string: "https://openrouter.ai/api/v1")!

    enum Failure: Error, Equatable {
        case noKey
        case badKey
        /// Manages other keys, cannot ask a model.
        case managementKey
        case noCredit
        case busy
        case offline
        case timedOut
        case server(Int)
        /// The answer cannot be the same text in another tone.
        case rejected

        init(_ error: any Error) {
            if let failure = error as? Failure {
                self = failure
                return
            }
            switch (error as? URLError)?.code {
            case .timedOut: self = .timedOut
            case .some: self = .offline
            case nil: self = .server(0)
            }
        }

        /// nil for a 2xx.
        init?(status: Int) {
            switch status {
            case 200..<300: return nil
            case 401, 403: self = .badKey
            case 402: self = .noCredit
            case 429: self = .busy
            default: self = .server(status)
            }
        }

        /// One short line for the keyboard's bar: why, never the text itself.
        var message: String {
            switch self {
            case .noKey: return String(localized: "Dodaj klucz AI w aplikacji Captylo.")
            case .badKey, .managementKey: return String(localized: "Klucz AI nie działa. Tekst jest bez zmian.")
            case .noCredit: return String(localized: "Brak środków na koncie AI. Tekst jest bez zmian.")
            case .busy: return String(localized: "AI ma za dużo zapytań. Tekst jest bez zmian.")
            case .offline: return String(localized: "Brak internetu. Tekst jest bez zmian.")
            case .timedOut: return String(localized: "AI nie odpowiada. Tekst jest bez zmian.")
            case .server, .rejected: return String(localized: "Nie udało się zmienić stylu, tekst jest bez zmian.")
            }
        }
    }

    /// Nothing is kept on the phone: no cache, no cookies.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        // The whole answer, not only the wait for its first byte: the user waits for the text.
        configuration.timeoutIntervalForResource = 10
        return URLSession(configuration: configuration)
    }()

    static func request(text: String, instructions: String, key: String) -> URLRequest {
        var request = request(path: "chat/completions", key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(Body(
            model: model,
            messages: [.init(role: "system", content: instructions), .init(role: "user", content: text)],
            temperature: 0,
            max_tokens: 200 + text.count * 2,
            reasoning: .init(enabled: false),
            // Only providers that say they do not collect the texts.
            provider: .init(sort: "latency", data_collection: "deny")
        ))
        return request
    }

    /// Says whether the key works, without sending any text.
    static func keyCheck(key: String) -> URLRequest {
        request(path: "auth/key", key: key)
    }

    /// Throws when the key cannot change texts. A management key passes the check itself but may
    /// not ask a model.
    static func readKeyCheck(_ data: Data, status: Int) throws {
        if let failure = Failure(status: status) { throw failure }
        guard let reply = try? JSONDecoder().decode(KeyReply.self, from: data) else { throw Failure.server(status) }
        if reply.data.is_management_key == true { throw Failure.managementKey }
    }

    /// The text in the answer; throws a `Failure` for an error or a cut answer.
    static func answer(_ data: Data, status: Int) throws -> String {
        if let failure = Failure(status: status) { throw failure }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw Failure.server(status) }
        // Errors also come inside a 200.
        if let error = reply.error { throw Failure(status: error.code ?? 500) ?? .server(500) }
        guard let choice = reply.choices?.first, choice.finish_reason != "length", let text = choice.message?.content else {
            throw Failure.rejected
        }
        return text
    }

    private static func request(path: String, key: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("Captylo", forHTTPHeaderField: "X-Title")
        request.setValue("https://captylo.com", forHTTPHeaderField: "HTTP-Referer")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private struct Body: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }

        struct Reasoning: Encodable {
            let enabled: Bool
        }

        struct Provider: Encodable {
            let sort: String
            let data_collection: String
        }

        let model: String
        let messages: [Message]
        let temperature: Double
        let max_tokens: Int
        let reasoning: Reasoning
        let provider: Provider
    }

    private struct KeyReply: Decodable {
        struct Key: Decodable {
            let is_management_key: Bool?
        }

        let data: Key
    }

    private struct Reply: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }

            let message: Message?
            let finish_reason: String?
        }

        struct APIError: Decodable {
            let code: Int?
        }

        let choices: [Choice]?
        let error: APIError?
    }
}
