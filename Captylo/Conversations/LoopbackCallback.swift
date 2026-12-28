import Foundation
import Network
import os

/// Waits for the browser to come back from a sign-in at `http://127.0.0.1:<port>/callback`
/// (RFC 8252). Listens on this Mac only, and only during the sign-in.
final class LoopbackCallback: Sendable {
    static let path = "/callback"

    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.captylo.app.sign-in")
    private let requests: AsyncStream<URLComponents>
    private let received: AsyncStream<URLComponents>.Continuation

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        (requests, received) = AsyncStream.makeStream()
    }

    /// Starts listening; the address to register and send with the sign-in.
    func start() async throws -> URL {
        let received = received
        let queue = queue
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                let callback = data.flatMap(Self.callback)
                connection.send(content: Self.response(found: callback != nil), completion: .contentProcessed { _ in
                    connection.cancel()
                })
                if let callback {
                    received.yield(callback)
                }
            }
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<UInt16, any Error>?>(initialState: continuation)
            let listener = listener
            listener.stateUpdateHandler = { state in
                let result: Result<UInt16, any Error>
                switch state {
                case .ready: result = .success(listener.port?.rawValue ?? 0)
                case .failed(let error): result = .failure(error)
                case .cancelled: result = .failure(CancellationError())
                default: return
                }
                pending.withLock { waiting in
                    waiting?.resume(with: result)
                    waiting = nil
                }
            }
            listener.start(queue: queue)
        }
        guard port != 0, let url = URL(string: "http://127.0.0.1:\(port)\(Self.path)") else {
            throw ConversationError.signInCancelled
        }
        return url
    }

    /// The code of the callback that carries our `state`; others are ignored.
    func code(state: String, timeout: Duration) async throws -> String {
        let timer = Task { [received] in
            try await Task.sleep(for: timeout)
            received.finish()
        }
        defer { timer.cancel() }
        for await callback in requests {
            let items = callback.queryItems ?? []
            guard items.first(where: { $0.name == "state" })?.value == state else { continue }
            guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else { break }
            return code
        }
        // Cancelling also ends the loop: the user stopped it, nothing went wrong.
        try Task.checkCancellation()
        throw ConversationError.signInCancelled
    }

    func stop() {
        received.finish()
        listener.cancel()
    }

    /// The query of "GET /callback?... HTTP/1.1"; nil for anything else (a favicon).
    static func callback(_ request: Data) -> URLComponents? {
        guard let line = String(decoding: request, as: UTF8.self).split(separator: "\r\n").first else { return nil }
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET",
              let components = URLComponents(string: String(parts[1])), components.path == path else { return nil }
        return components
    }

    private static func response(found: Bool) -> Data {
        let text = found ? String(localized: "Gotowe. Możesz wrócić do Captylo.") : ""
        let body = "<!doctype html><meta charset=\"utf-8\"><title>Captylo</title><p style=\"font:18px system-ui;margin:20vh auto;text-align:center\">\(text)</p>"
        let head = "HTTP/1.1 \(found ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
        return Data((head + body).utf8)
    }
}
