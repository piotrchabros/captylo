import Foundation

/// `spoken.json`: the texts "Wspólne słowa" shares. What was dictated on this iPhone while
/// connected, and what came from the other devices. Nothing is written before the user connects.
actor SpokenArchive {
    private struct File: Codable {
        var records: [String: SyncRecord] = [:]
        /// Keys of what was dictated here.
        var own: Set<String> = []
        /// Own keys the user deleted.
        var removed: Set<String> = []
    }

    private let fileURL: URL
    private lazy var file: File = {
        guard let data = try? Data(contentsOf: fileURL) else { return File() }
        do {
            return try JSONDecoder().decode(File.self, from: data)
        } catch {
            Log.data.error("Spoken texts unreadable, set aside: \(error.localizedDescription, privacy: .public)")
            try? data.write(to: fileURL.appendingPathExtension("broken"), options: .atomic)
            return File()
        }
    }()

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    var local: SyncLocal { SyncLocal(records: Array(file.records.values), removed: file.removed) }
    var texts: [(date: Date, text: String)] { file.records.values.map { ($0.date, $0.text) } }

    func add(_ text: String, at date: Date = .now) throws {
        let record = SyncRecord(kind: .dictation, id: UUID().uuidString, date: date, text: text, origin: "iPhone")
        file.records[record.key] = record
        file.own.insert(record.key)
        try save()
    }

    /// Texts too old for any range of "Bogactwo słów" stay on the server only.
    func apply(_ records: [SyncRecord], now: Date = .now) throws {
        let oldest = now.addingTimeInterval(-Double(VocabularyStore.dayLimit) * 86_400)
        for record in records where record.kind == .dictation || record.kind == .conversation {
            file.records[record.key] = record.isRemoved || record.date < oldest ? nil : record
        }
        try save()
    }

    /// Deletes what was dictated on this iPhone, here and at the next sync everywhere.
    func deleteOwn() throws {
        for key in file.own {
            file.records[key] = nil
        }
        file.removed.formUnion(file.own)
        file.own = []
        try save()
    }

    /// After disconnecting: the words said here keep counting, the other devices' go.
    func keepOwn() throws {
        file.records = file.records.filter { file.own.contains($0.key) }
        try save()
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(file).write(to: fileURL, options: .atomic)
    }
}
