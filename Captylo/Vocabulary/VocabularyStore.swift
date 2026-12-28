import Foundation
import Observation

/// A word the user picked to use more often.
struct LearningWord: Codable, Sendable, Equatable {
    /// Uses that make a word learned.
    static let goal = 3

    /// `VocabularyWord.key`
    var key: String
    /// As shown, "starać się".
    var text: String
    /// The common word it stands in for, "próbować".
    var insteadOf: String
    var addedAt: Date
}

/// `vocabulary.json`: the words being learned, the ones never to suggest and, on iOS, the counted
/// days. The Mac counts from its history instead, so a deleted dictation leaves nothing behind;
/// iOS keeps no history, only these counts (and, while the words are shared, `SpokenArchive`).
@MainActor
@Observable
final class VocabularyStore {
    private struct File: Codable {
        var learning: [LearningWord] = []
        var hidden: Set<String> = []
        var days: [VocabularyDay] = []
        /// The base forms in `SpokenWindow`, in the order they were said (iOS).
        var recent: [String]?
    }

    /// Days kept on iOS.
    nonisolated static let dayLimit = 400

    private var file: File
    @ObservationIgnored private let fileURL: URL

    var learning: [LearningWord] { file.learning }
    var hidden: Set<String> { file.hidden }
    var days: [VocabularyDay] { file.days }

    init(fileURL: URL) {
        self.fileURL = fileURL
        guard let data = try? Data(contentsOf: fileURL) else {
            file = File()
            return
        }
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            Log.data.error("Vocabulary file unreadable, set aside: \(error.localizedDescription, privacy: .public)")
            file = File()
            try? data.write(to: fileURL.appendingPathExtension("broken"), options: .atomic)
        }
    }

    func learn(_ alternative: Synonyms.Alternative, insteadOf word: String, now: Date = .now) {
        learn(LearningWord(key: alternative.key, text: alternative.text, insteadOf: word, addedAt: now))
    }

    func learn(_ word: LearningWord) {
        guard !file.learning.contains(where: { $0.key == word.key }) else { return }
        file.learning.append(word)
        save()
    }

    func stopLearning(_ key: String) {
        file.learning.removeAll { $0.key == key }
        save()
    }

    /// Never suggests words for `key` again.
    func hide(_ key: String) {
        file.hidden.insert(key)
        save()
    }

    /// Counts one take (iOS).
    func record(_ words: [VocabularyWord], at now: Date = .now, calendar: Calendar = .current) {
        guard !words.isEmpty else { return }
        let today = calendar.startOfDay(for: now)
        if file.days.last?.date != today {
            file.days.append(VocabularyDay(date: today))
        }
        var window = SpokenWindow(keys: file.recent ?? [])
        file.days[file.days.count - 1].add(words, window: &window)
        file.recent = Array(window.keys)
        file.days = Array(file.days.suffix(Self.dayLimit))
        save()
    }

    func deleteDays() {
        file.days = []
        file.recent = nil
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(file).write(to: fileURL, options: .atomic)
        } catch {
            Log.data.error("Vocabulary save failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
