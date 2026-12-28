import AppKit
import Foundation
import Observation

/// Keeps "Bogactwo słów" fed with the user's own words from connected services: signs in, reads new
/// conversations at launch and every hour, and asks for tips on the recent ones.
@MainActor
@Observable
final class ConversationSync {
    /// Days read at the first sync.
    static let firstDays = 90
    /// A transcript may appear this many days after its conversation.
    static let lateDays = 3
    /// Tips only for conversations the user still remembers, a few at a time.
    static let tipDays = 7
    static let tipsPerSync = 5
    private static let interval: Duration = .seconds(3600)

    let store: ConversationStore
    private(set) var isSyncing = false
    private(set) var isConnecting = false
    /// The last failure per connection id.
    private(set) var errors: [String: String] = [:]
    private(set) var connectError: String?
    /// Tips are wanted but there is no AI to ask.
    private(set) var tipsUnavailable = false

    @ObservationIgnored private let keyStore: KeyStore
    @ObservationIgnored private let advisor: SpeechAdvisor
    @ObservationIgnored private let learning: @MainActor () -> [String]
    /// The design preview and the test host never reach the network.
    @ObservationIgnored private let isOffline: Bool
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var connecting: Task<Void, Never>?

    init(store: ConversationStore, keyStore: KeyStore, advisor: SpeechAdvisor, isOffline: Bool, learning: @escaping @MainActor () -> [String]) {
        self.store = store
        self.keyStore = keyStore
        self.advisor = advisor
        self.isOffline = isOffline
        self.learning = learning
    }

    func start() {
        guard loop == nil, !isOffline else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sync()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    // MARK: Connections

    func connectPocket() {
        connect(.pocket, to: ConversationConnection.pocketEndpoint)
    }

    func connectCalendar(_ address: String) {
        guard let endpoint = ConversationConnection.calendarEndpoint(address) else {
            connectError = ConversationError.badAddress.errorDescription
            return
        }
        connect(.calendar, to: endpoint)
    }

    func cancelConnecting() {
        connecting?.cancel()
    }

    func disconnect(_ connection: ConversationConnection) {
        store.remove(connection)
        errors[connection.id] = nil
        keyStore.removeInBackground(account: connection.keychainAccount)
    }

    private func connect(_ kind: ConversationConnection.Kind, to endpoint: URL) {
        guard !isConnecting, !isOffline else { return }
        isConnecting = true
        connectError = nil
        connecting = Task {
            defer { isConnecting = false }
            do {
                let credential = try await MCPSignIn().signIn(to: endpoint, scope: ConversationReader.scope(kind)) { page in
                    _ = await MainActor.run { NSWorkspace.shared.open(page) }
                }
                // Several addresses may lead to one server; it says which one is its own.
                let server = URL(string: credential.resource) ?? endpoint
                let client = MCPClient(endpoint: server, credential: credential) { _ in }
                let owner = try await ConversationReader(kind: kind) { try await client.call($0, $1) }.owner()
                let connection = ConversationConnection(
                    id: "\(server.host() ?? kind.rawValue)#\(owner.id)", kind: kind, endpoint: server, ownName: owner.name
                )
                try await Self.save(credential, for: connection, in: keyStore)
                store.add(connection)
                errors[connection.id] = nil
                Task { await sync() }
            } catch where Task.isCancelled {
                // The user pressed "Anuluj"; a request cut short fails with its own error.
            } catch {
                connectError = Self.text(error)
                Log.app.error("Conversation service sign-in failed: \(Self.kind(error), privacy: .public)")
            }
        }
    }

    // MARK: Sync

    func sync(now: Date = .now) async {
        guard !isSyncing, !isOffline, !store.connections.isEmpty else { return }
        isSyncing = true
        defer { isSyncing = false }
        for connection in store.connections {
            do {
                try await read(connection, now: now)
                store.markSynced(connection.id, at: now)
                errors[connection.id] = nil
            } catch {
                errors[connection.id] = Self.text(error)
                Log.app.error("Conversation sync failed: \(Self.kind(error), privacy: .public)")
            }
        }
        await writeTips(now: now)
    }

    private func read(_ connection: ConversationConnection, now: Date) async throws {
        let keyStore = keyStore
        guard case .value(let saved?) = await keyStore.load(connection.keychainAccount, timeout: .seconds(30)),
              let credential = try? JSONDecoder().decode(MCPCredential.self, from: Data(saved.utf8)) else {
            throw ConversationError.signedOut
        }
        let client = MCPClient(endpoint: connection.endpoint, credential: credential) { renewed in
            try? await Self.save(renewed, for: connection, in: keyStore)
        }
        let since = connection.syncedAt?.addingTimeInterval(-Double(Self.lateDays) * 86_400)
            ?? now.addingTimeInterval(-Double(Self.firstDays) * 86_400)
        let store = store
        try await ConversationReader(kind: connection.kind) { try await client.call($0, $1) }
            .read(connection, since: since, known: Set(store.conversations.map(\.id))) { conversation in
                await store.add(conversation)
            }
    }

    /// Tips for the newest conversations that have none yet.
    func writeTips(now: Date = .now) async {
        tipsUnavailable = false
        guard store.wantsTips else { return }
        let oldest = now.addingTimeInterval(-Double(Self.tipDays) * 86_400)
        let waiting = store.conversations.filter { $0.tips == nil && !$0.text.isEmpty && $0.date >= oldest }
        for conversation in waiting.prefix(Self.tipsPerSync) {
            // Switched off, or disconnected, while the one before was being read.
            guard store.wantsTips, store.conversations.contains(where: { $0.id == conversation.id }) else { return }
            switch await advisor.tips(for: conversation.text, learning: learning()) {
            case .tips(let tips):
                store.setTips(tips, for: conversation.id)
            case .unavailable:
                tipsUnavailable = true
                return
            case .failed:
                return
            }
        }
    }

    // MARK: Helpers

    /// Off the main actor: a Keychain prompt may block.
    private nonisolated static func save(_ credential: MCPCredential, for connection: ConversationConnection, in keyStore: KeyStore) async throws {
        try keyStore.set(String(decoding: try JSONEncoder().encode(credential), as: UTF8.self), account: connection.keychainAccount)
    }

    private static func text(_ error: any Error) -> String {
        (error as? ConversationError)?.errorDescription ?? String(localized: "Brak połączenia z usługą. Captylo spróbuje później.")
    }

    /// For the log: the kind of failure, never an address or a title.
    private static func kind(_ error: any Error) -> String {
        if let error = error as? ConversationError { return String(describing: error) }
        return "\((error as NSError).domain) \((error as NSError).code)"
    }
}
