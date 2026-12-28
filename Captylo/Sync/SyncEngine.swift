import Foundation

/// What a device has now. A dictation counts as deleted only when it is named in `removed`, so a
/// lost or empty store never empties the server.
struct SyncLocal: Sendable {
    var records: [SyncRecord] = []
    /// Keys of what the user deleted here.
    var removed: Set<String> = []
}

/// Makes this device and the server the same. `sync.json` remembers the digest of every record both
/// sides had after the last run, so a change is told apart from a difference; it holds no text.
/// The caller runs one `run` at a time.
actor SyncEngine {
    struct Ledger: Codable, Sendable {
        struct Entry: Codable, Sendable, Equatable {
            /// nil for a removed record.
            var digest: String?
            /// First sent from here.
            var isMine: Bool
        }

        var server: URL
        var syncedAt: Date?
        /// Names the server's database; another one gets everything again.
        var epoch: String?
        var cursor = 0
        var entries: [String: Entry] = [:]
    }

    static let batchCount = 200
    static let batchBytes = 2_000_000

    private let fileURL: URL
    private var ledger: Ledger?

    init(fileURL: URL) {
        self.fileURL = fileURL
        ledger = Self.load(fileURL)
    }

    static func load(_ fileURL: URL) -> Ledger? {
        (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(Ledger.self, from: $0) }
    }

    func forget() {
        ledger = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// `apply` stores the records of other devices here before they count as received.
    func run(
        client: SyncClient,
        now: Date = .now,
        local: @Sendable () async throws -> SyncLocal,
        apply: @Sendable ([SyncRecord]) async throws -> Void
    ) async throws {
        let cipher = SyncCipher(key: client.link.key)
        var state = ledger ?? Ledger(server: client.link.server)
        var here = Here(try await local())

        var didApply = false
        var more = true
        while more {
            let page = try await client.changes(after: state.cursor)
            try Task.checkCancellation()
            if let epoch = state.epoch, epoch != page.epoch {
                state = Ledger(server: state.server, epoch: page.epoch)
                continue
            }
            state.epoch = page.epoch
            var incoming: [SyncRecord] = []
            for item in page.items {
                let record = try cipher.open(item)
                if Self.receive(record, here: here, entries: &state.entries) {
                    incoming.append(record)
                }
                state.cursor = max(state.cursor, item.seq ?? 0)
            }
            if !incoming.isEmpty {
                try await apply(incoming)
                didApply = true
            }
            try save(state)
            more = page.more && !page.items.isEmpty
        }

        if didApply {
            here = Here(try await local())
        }
        var batch: [(record: SyncRecord, item: SyncItem)] = []
        var bytes = 0
        for record in Self.outgoing(here: here, entries: state.entries) {
            let item = try cipher.seal(record)
            if batch.count == Self.batchCount || (!batch.isEmpty && bytes + item.data.count > Self.batchBytes) {
                try await push(batch, client: client, state: &state)
                batch = []
                bytes = 0
            }
            batch.append((record, item))
            bytes += item.data.count
        }
        if !batch.isEmpty {
            try await push(batch, client: client, state: &state)
        }
        state.syncedAt = now
        try save(state)
    }

    private func push(_ batch: [(record: SyncRecord, item: SyncItem)], client: SyncClient, state: inout Ledger) async throws {
        try Task.checkCancellation()
        // Another database since the pull: the next run starts over with it.
        guard try await client.put(batch.map(\.item)) == state.epoch else { throw URLError(.badServerResponse) }
        for (record, _) in batch {
            let isMine = state.entries[record.key]?.isMine ?? true
            state.entries[record.key] = Ledger.Entry(digest: record.isRemoved ? nil : record.digest, isMine: isMine)
        }
        try save(state)
    }

    private func save(_ state: Ledger) throws {
        ledger = state
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: fileURL, options: .atomic)
    }

    // MARK: Decisions

    private struct Here {
        var records: [String: SyncRecord]
        var digests: [String: String]
        var removed: Set<String>

        init(_ local: SyncLocal) {
            records = Dictionary(local.records.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            digests = records.mapValues(\.digest)
            removed = local.removed
        }
    }

    /// Notes a record from the server; true when this device has to store it. What was changed or
    /// deleted here since the last run wins and goes out with the push.
    private static func receive(_ record: SyncRecord, here: Here, entries: inout [String: Ledger.Entry]) -> Bool {
        let key = record.key
        let known = entries[key]
        let current = here.digests[key]
        if record.isRemoved {
            if let current, let known, known.digest != current { return false }
            entries[key] = Ledger.Entry(digest: nil, isMine: known?.isMine ?? false)
            return current != nil
        }
        let digest = record.digest
        if here.removed.contains(key) || current == digest {
            entries[key] = Ledger.Entry(digest: digest, isMine: known?.isMine ?? (current != nil))
            return false
        }
        if let current, known?.digest != current { return false }
        entries[key] = Ledger.Entry(digest: digest, isMine: false)
        return true
    }

    private static func outgoing(here: Here, entries: [String: Ledger.Entry]) -> [SyncRecord] {
        var records = here.records.values.filter { entries[$0.key]?.digest != here.digests[$0.key] }
        for (key, entry) in entries where entry.digest != nil && here.records[key] == nil {
            let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let kind = SyncRecord.Kind(rawValue: parts[0]) else { continue }
            let isGone = switch kind {
            case .dictation: here.removed.contains(key)
            case .conversation: entry.isMine
            case .learning, .hidden: true
            }
            if isGone {
                records.append(.removal(of: kind, id: parts[1]))
            }
        }
        return records.sorted { ($0.date, $0.key) < ($1.date, $1.key) }
    }
}
