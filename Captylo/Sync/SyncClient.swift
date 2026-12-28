import Foundation

/// A sealed record as the server stores it.
struct SyncItem: Codable, Sendable, Equatable {
    var id: String
    /// Its place in the server's order of changes; nil on the way there.
    var seq: Int?
    var data: Data
}

/// The two calls of the user's sync server (`selfhost/sync_server.py`).
struct SyncClient: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    struct Page: Decodable, Sendable {
        var epoch: String
        var items: [SyncItem]
        var more: Bool
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }()

    let link: SyncLink
    var send: Send = overNetwork

    static let overNetwork: Send = { try await session.data(for: $0) }

    func changes(after seq: Int) async throws -> Page {
        try await call(query: [URLQueryItem(name: "after", value: String(seq))], body: nil)
    }

    /// The epoch of the server that took them.
    func put(_ items: [SyncItem]) async throws -> String {
        struct Body: Encodable { var items: [SyncItem] }
        struct Answer: Decodable { var epoch: String }
        let answer: Answer = try await call(query: [], body: try JSONEncoder().encode(Body(items: items)))
        return answer.epoch
    }

    private func call<Answer: Decodable>(query: [URLQueryItem], body: Data?) async throws -> Answer {
        var url = link.server.appending(path: "v1/changes")
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(link.accessCode)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await send(request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200:
            guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw SyncError.notCaptylo }
            return answer
        case 401: throw SyncError.unauthorized
        case 507: throw SyncError.full
        case .some(500...): throw URLError(.badServerResponse)
        default: throw SyncError.notCaptylo
        }
    }
}
