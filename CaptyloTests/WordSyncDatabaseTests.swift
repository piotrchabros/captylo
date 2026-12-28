import Foundation
import Testing
@testable import Captylo

struct WordSyncDatabaseTests {
    @Test func dictationsOfThePhoneJoinTheHistory() async throws {
        let database = Database(modelContainer: try Store.makeInMemoryContainer())
        let own = DictationRecord(text: "z Maca", enhancedText: "wersja AI", status: .completed)
        try await database.save(own)
        try await database.save(DictationRecord(text: "z pliku", status: .completed, source: .file))
        let phone = SyncRecord(kind: .dictation, id: UUID().uuidString, date: .now, text: "z telefonu", origin: "iPhone")
        try await database.insertSynced([phone, phone])

        let local = try await database.syncDictations()
        #expect(Set(local.records.map(\.text)) == ["z Maca", "z telefonu"])
        // The same digest here and there, or every run would send it again.
        #expect(local.records.first { $0.id == phone.id }?.digest == phone.digest)
        #expect(try await database.history(query: "telefonu", limit: 5).first?.modelName == "iPhone")
        #expect(try await database.spokenTexts(since: .distantPast).count == 2)
        // The dictation and the file: the statistics leave out the phone, whose times are not known.
        #expect(try await database.dashboard(days: 7).sessions == 2)
    }

    @Test func aDeletedDictationIsNamedAndNeverComesBack() async throws {
        let database = Database(modelContainer: try Store.makeInMemoryContainer())
        let phone = SyncRecord(kind: .dictation, id: UUID().uuidString, date: .now, text: "z telefonu", origin: "iPhone")
        try await database.insertSynced([phone])
        _ = try await database.delete(ids: [try #require(UUID(uuidString: phone.id))])
        #expect(try await database.syncDictations().removed == [phone.key])
        try await database.insertSynced([phone])
        #expect(try await database.syncDictations().records.isEmpty)
    }
}
