import Foundation
import Observation

/// "Wspólne słowa": keeps "Bogactwo słów" the same on the user's devices through their own server.
/// Off until the user connects one. The Mac and the iPhone differ only in the closures.
@MainActor
@Observable
final class WordSync {
    /// Where the link with the key is kept: the Keychain.
    struct Secrets: Sendable {
        var load: @Sendable () async -> String?
        var save: @Sendable (String) async throws -> Void
        var remove: @Sendable () async -> Void
    }

    private static let interval: Duration = .seconds(900)

    /// nil while not connected.
    private(set) var server: URL?
    private(set) var syncedAt: Date?
    private(set) var isSyncing = false
    private(set) var error: String?
    /// Goes up when another device's words landed here.
    private(set) var version = 0

    var isConnected: Bool { server != nil }

    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let secrets: Secrets
    @ObservationIgnored private let isOffline: Bool
    @ObservationIgnored private let send: SyncClient.Send
    @ObservationIgnored private let isPaused: @MainActor () -> Bool
    @ObservationIgnored private let local: @Sendable () async throws -> SyncLocal
    @ObservationIgnored private let apply: @Sendable ([SyncRecord]) async throws -> Void
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, any Error>?
    @ObservationIgnored private var runsAgain = false
    @ObservationIgnored private var isDisconnecting = false

    init(
        fileURL: URL,
        secrets: Secrets,
        isOffline: Bool = false,
        send: @escaping SyncClient.Send = SyncClient.overNetwork,
        isPaused: @escaping @MainActor () -> Bool = { false },
        local: @escaping @Sendable () async throws -> SyncLocal,
        apply: @escaping @Sendable ([SyncRecord]) async throws -> Void
    ) {
        engine = SyncEngine(fileURL: fileURL)
        self.secrets = secrets
        self.isOffline = isOffline
        self.send = send
        self.isPaused = isPaused
        self.local = local
        self.apply = apply
        let ledger = SyncEngine.load(fileURL)
        server = ledger?.server
        syncedAt = ledger?.syncedAt
    }

    /// Syncs now and every 15 minutes.
    func start() {
        guard loop == nil, !isOffline else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sync()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    // MARK: Connecting

    /// `address` may also be the whole link of a device that is already connected.
    func connect(address: String, accessCode: String) async {
        do {
            let isLink = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("captylo:")
            await connect(try isLink ? SyncLink(text: address) : SyncLink(address: address, accessCode: accessCode))
        } catch {
            self.error = Self.text(error)
        }
    }

    /// Connected once the first run went through; a failed one leaves nothing behind.
    func connect(_ link: SyncLink) async {
        guard !isOffline, !isConnected, !isSyncing, !isDisconnecting else { return }
        isSyncing = true
        defer { isSyncing = false }
        error = nil
        do {
            try await secrets.save(link.text)
            try await run(link)
            server = link.server
        } catch {
            await engine.forget()
            await secrets.remove()
            self.error = Self.text(error)
        }
    }

    /// Stops here; the server and the other devices keep what they have.
    func disconnect() async {
        isDisconnecting = true
        defer { isDisconnecting = false }
        // First: a sync that waits for the Keychain must not start a run after the clean-up.
        server = nil
        running?.cancel()
        _ = await running?.result
        await engine.forget()
        await secrets.remove()
        syncedAt = nil
        error = nil
    }

    /// The link for the next device, for the QR code. It holds the key.
    func link() async -> SyncLink? {
        await secrets.load().flatMap { try? SyncLink(text: $0) }
    }

    // MARK: Sync

    func sync() async {
        guard isConnected, !isOffline, !isPaused() else { return }
        guard running == nil else {
            runsAgain = true
            return
        }
        repeat {
            runsAgain = false
            do {
                guard let link = await link() else { throw SyncError.signedOut }
                guard isConnected, running == nil else { return }
                try await run(link)
            } catch {
                self.error = isConnected ? Self.text(error) : nil
                return
            }
        } while runsAgain && isConnected
    }

    private func run(_ link: SyncLink) async throws {
        let (engine, send, local, apply) = (engine, send, local, apply)
        let applied: @Sendable ([SyncRecord]) async throws -> Void = { [weak self] records in
            try await apply(records)
            await self?.landed()
        }
        let task = Task { try await engine.run(client: SyncClient(link: link, send: send), local: local, apply: applied) }
        running = task
        isSyncing = true
        defer {
            running = nil
            isSyncing = false
        }
        try await task.value
        syncedAt = .now
        error = nil
    }

    private func landed() {
        version += 1
    }

    private static func text(_ error: any Error) -> String {
        Log.data.error("Word sync failed: \(kind(error), privacy: .public)")
        return (error as? SyncError)?.errorDescription ?? String(localized: "Brak połączenia z serwerem. Captylo spróbuje później.")
    }

    /// For the log: the kind of failure, never an address or a text.
    private static func kind(_ error: any Error) -> String {
        if let error = error as? SyncError { return String(describing: error) }
        return "\((error as NSError).domain) \((error as NSError).code)"
    }
}
