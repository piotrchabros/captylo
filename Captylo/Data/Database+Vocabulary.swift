import Foundation
import SwiftData

extension Database {
    /// What the user said since `date`, before any AI: the source of "Bogactwo słów". Files and
    /// imports are left out, because other people may speak in them.
    func spokenTexts(since date: Date) throws -> [(date: Date, text: String)] {
        let completed = DictationStatus.completed.rawValue
        let dictation = DictationSource.dictation.rawValue
        var descriptor = FetchDescriptor<Dictation>(
            predicate: #Predicate { $0.createdAt >= date && $0.status == completed && $0.source == dictation },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        descriptor.propertiesToFetch = [\.createdAt, \.text]
        return try modelContext.fetch(descriptor).map { ($0.createdAt, $0.text) }
    }
}
