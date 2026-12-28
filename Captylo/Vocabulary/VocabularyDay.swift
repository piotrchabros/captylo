import Foundation

/// The words of one local day, and how varied the last 2000 words were when it ended.
struct VocabularyDay: Codable, Sendable, Equatable {
    /// Start of the day.
    var date: Date
    var words = 0
    /// Uses per content word (`VocabularyWord.key`).
    var counts: [String: Int] = [:]
    /// `SpokenWindow` after the day's last word; nil for days counted before it was measured.
    var windowWords: Int?
    var windowDifferent: Int?

    init(date: Date) {
        self.date = date
    }

    /// 0...1; nil until 2000 words were said, up to and including this day.
    var variation: Double? {
        guard let windowWords, let windowDifferent, windowWords >= SpokenWindow.size else { return nil }
        return Double(windowDifferent) / Double(windowWords)
    }

    /// The content word used most, nil while none came back.
    var top: (key: String, count: Int)? {
        counts.filter { $0.value > 1 }
            .min { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { ($0.key, $0.value) }
    }

    /// `window` goes on from the day before.
    mutating func add(_ spoken: [VocabularyWord], window: inout SpokenWindow) {
        for word in spoken {
            words += 1
            if word.isContent {
                counts[word.key, default: 0] += 1
            }
            window.add(word.key)
        }
        windowWords = window.words
        windowDifferent = window.different
    }

    /// One entry per date, oldest first: two counts of the same day add up. Two windows cannot be
    /// joined, so the fuller one stays, and the later in `days` of two equal ones.
    static func merged(_ days: [VocabularyDay]) -> [VocabularyDay] {
        var merged: [Date: VocabularyDay] = [:]
        for day in days {
            var sum = merged[day.date] ?? VocabularyDay(date: day.date)
            sum.words += day.words
            if day.windowWords ?? 0 >= sum.windowWords ?? 0 {
                sum.windowWords = day.windowWords
                sum.windowDifferent = day.windowDifferent
            }
            sum.counts.merge(day.counts, uniquingKeysWith: +)
            merged[day.date] = sum
        }
        return merged.values.sorted { $0.date < $1.date }
    }

    /// Days out of dated texts (the Mac's history), oldest first.
    static func days(of texts: [(date: Date, text: String)], analyzer: VocabularyAnalyzer, calendar: Calendar) -> [VocabularyDay] {
        var days: [VocabularyDay] = []
        var window = SpokenWindow()
        for item in texts.sorted(by: { $0.date < $1.date }) {
            let date = calendar.startOfDay(for: item.date)
            if days.last?.date != date {
                days.append(VocabularyDay(date: date))
            }
            days[days.count - 1].add(analyzer.words(in: item.text), window: &window)
        }
        return days
    }
}
