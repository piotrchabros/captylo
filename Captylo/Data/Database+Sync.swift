import Foundation
import SwiftData

extension Database {
    /// Every finished dictation and the ids of the deleted ones, for `WordSync`. Files and imports
    /// are left out, as in `spokenTexts`.
    func syncDictations() throws -> SyncLocal {
        let completed = DictationStatus.completed.rawValue
        let dictation = DictationSource.dictation.rawValue
        var descriptor = FetchDescriptor<Dictation>(predicate: #Predicate { $0.status == completed && $0.source == dictation })
        descriptor.propertiesToFetch = [\.id, \.createdAt, \.text]
        let records = try modelContext.fetch(descriptor).filter { !$0.text.isEmpty }.map {
            SyncRecord(kind: .dictation, id: $0.id.uuidString, date: $0.createdAt, text: $0.text, origin: "Mac")
        }
        return SyncLocal(records: records, removed: try deletedDictations())
    }

    /// Adds the dictations of other devices to the history, without a `UsageStat`: their length is
    /// not known. A row that is already here, or was deleted here, stays as it is.
    func insertSynced(_ records: [SyncRecord]) throws {
        let deleted = try deletedDictations()
        for record in records where record.kind == .dictation && !record.isRemoved && !deleted.contains(record.key) {
            guard let id = UUID(uuidString: record.id),
                  try modelContext.fetchCount(FetchDescriptor<Dictation>(predicate: #Predicate { $0.id == id })) == 0 else { continue }
            modelContext.insert(Dictation(DictationRecord(
                id: id, createdAt: record.date, text: record.text, status: .completed,
                modelName: record.origin.isEmpty ? nil : record.origin, wordCount: WordCounter.count(record.text)
            )))
        }
        try modelContext.save()
    }

    private func deletedDictations() throws -> Set<String> {
        let kind = TombstoneEntity.dictation.rawValue
        let rows = try modelContext.fetch(FetchDescriptor<Tombstone>(predicate: #Predicate { $0.kind == kind }))
        return Set(rows.map { SyncRecord.removal(of: .dictation, id: $0.entityID.uuidString).key })
    }
}
