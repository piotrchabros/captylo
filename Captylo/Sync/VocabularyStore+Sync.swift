import Foundation

/// The words being learned and the ones never to suggest are shared too.
extension VocabularyStore {
    var syncRecords: [SyncRecord] {
        learning.map { SyncRecord(kind: .learning, id: $0.key, date: $0.addedAt, learning: $0) }
            + hidden.map { SyncRecord(kind: .hidden, id: $0, date: Date(timeIntervalSinceReferenceDate: 0)) }
    }

    /// Takes what another device changed; records of other kinds are left alone.
    func apply(_ records: [SyncRecord]) {
        for record in records {
            switch record.kind {
            case .learning:
                stopLearning(record.id)
                if !record.isRemoved, let word = record.learning {
                    learn(word)
                }
            case .hidden where !record.isRemoved: hide(record.id)
            case .hidden, .dictation, .conversation: break
            }
        }
    }
}
