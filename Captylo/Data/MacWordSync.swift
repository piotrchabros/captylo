import Foundation

/// The Mac's side of `WordSync`: the dictation history, the connected conversations and the words
/// being learned.
@MainActor
enum MacWordSync {
    nonisolated static let keychainAccount = "word-sync"

    static func make(
        fileURL: URL,
        keyStore: KeyStore,
        database: Database,
        conversations: ConversationStore,
        vocabulary: VocabularyStore,
        isOffline: Bool,
        isPaused: @escaping @MainActor () -> Bool,
        didApply: @escaping @MainActor () -> Void
    ) -> WordSync {
        WordSync(
            fileURL: fileURL,
            secrets: WordSync.Secrets(
                load: {
                    guard case .value(let text) = await keyStore.load(keychainAccount, timeout: .seconds(30)) else { return nil }
                    return text
                },
                // Off the main actor: a Keychain prompt may block.
                save: { text in try await Task.detached { try keyStore.set(text, account: keychainAccount) }.value },
                remove: { keyStore.removeInBackground(account: keychainAccount) }
            ),
            isOffline: isOffline,
            isPaused: isPaused,
            local: {
                var local = try await database.syncDictations()
                local.records += await MainActor.run {
                    vocabulary.syncRecords + conversations.conversations.filter { !$0.text.isEmpty }.map {
                        SyncRecord(kind: .conversation, id: $0.id, date: $0.date, text: $0.text, origin: "Mac")
                    }
                }
                return local
            },
            apply: { records in
                let removed = records.filter { $0.isRemoved && $0.kind == .dictation }.compactMap { UUID(uuidString: $0.id) }
                await HistoryActions.removeRecordings(try await database.delete(ids: removed))
                try await database.insertSynced(records)
                await MainActor.run {
                    vocabulary.apply(records)
                    didApply()
                }
            }
        )
    }
}
