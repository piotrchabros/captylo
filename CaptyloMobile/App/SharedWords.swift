import Foundation
import Observation

/// The iPhone's side of `WordSync` and the days "Bogactwo słów" shows: the words counted on this
/// phone alone and the shared texts.
@MainActor
@Observable
final class SharedWords {
    let sync: WordSync
    let vocabulary: VocabularyStore
    /// Counted from the shared texts.
    private(set) var sharedDays: [VocabularyDay] = []

    /// Takes saved as text since the launch.
    private(set) var takes = 0

    @ObservationIgnored private let archive: SpokenArchive
    @ObservationIgnored private let analyzer: VocabularyAnalyzer?

    var days: [VocabularyDay] { VocabularyDay.merged(vocabulary.days + sharedDays) }

    init(folder: URL, analyzer: VocabularyAnalyzer?) {
        self.analyzer = analyzer
        let vocabulary = VocabularyStore(fileURL: folder.appending(path: "vocabulary.json"))
        let archive = SpokenArchive(fileURL: folder.appending(path: "spoken.json"))
        self.vocabulary = vocabulary
        self.archive = archive
        sync = WordSync(
            fileURL: folder.appending(path: "sync.json"),
            secrets: WordSync.Secrets(
                load: { SyncKeychain.read() }, save: { try SyncKeychain.save($0) }, remove: { SyncKeychain.delete() }
            ),
            local: {
                var local = await archive.local
                local.records += await vocabulary.syncRecords
                return local
            },
            apply: { records in
                try await archive.apply(records)
                await vocabulary.apply(records)
            }
        )
    }

    /// One take: kept as text only while connected, else just counted.
    func record(_ text: String) async {
        guard sync.isConnected else {
            if let analyzer { vocabulary.record(analyzer.words(in: text)) }
            return
        }
        do {
            try await archive.add(text)
            takes += 1
        } catch {
            Log.data.error("Spoken text not saved: \(error.localizedDescription, privacy: .public)")
        }
        await sync.sync()
    }

    func count() async {
        guard let analyzer else { return }
        let texts = await archive.texts
        sharedDays = await Task.detached(priority: .userInitiated) {
            VocabularyDay.days(of: texts, analyzer: analyzer, calendar: .current)
        }.value
    }

    func deleteOwn() async {
        vocabulary.deleteDays()
        try? await archive.deleteOwn()
        await count()
        await sync.sync()
    }

    func disconnect() async {
        await sync.disconnect()
        try? await archive.keepOwn()
        await count()
    }
}
