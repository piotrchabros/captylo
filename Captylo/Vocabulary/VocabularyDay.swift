import Foundation

/// The words of one local day.
///
/// The variation is the moving-average type-token ratio: how many of every 50 words in a row are
/// different, averaged over the day. The plain share of different words would fall with every
/// extra sentence, so a talkative day would always look poor; this one compares any two days.
/// 100% means that no word came back within 50 words.
struct VocabularyDay: Codable, Sendable, Equatable {
    static let window = 50

    /// Start of the day.
    var date: Date
    var words = 0
    /// Sum of the shares of different words, one per full window, and the number of windows.
    var windowSum = 0.0
    var windows = 0
    /// The last words (at most a window), so the next take continues the day.
    var tail: [String] = []
    /// Uses per content word (`VocabularyWord.key`).
    var counts: [String: Int] = [:]

    init(date: Date) {
        self.date = date
    }

    /// 0...1; nil until the day has a full window of words.
    var variation: Double? {
        windows > 0 ? windowSum / Double(windows) : nil
    }

    /// The content word used most, nil while none came back.
    var top: (key: String, count: Int)? {
        counts.filter { $0.value > 1 }
            .min { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { ($0.key, $0.value) }
    }

    mutating func add(_ spoken: [VocabularyWord]) {
        var recent = tail[...]
        var uses: [String: Int] = [:]
        for key in recent {
            uses[key, default: 0] += 1
        }
        for word in spoken {
            words += 1
            if word.isContent {
                counts[word.key, default: 0] += 1
            }
            recent.append(word.key)
            uses[word.key, default: 0] += 1
            if recent.count > Self.window, let oldest = recent.popFirst() {
                uses[oldest, default: 1] -= 1
                if uses[oldest] == 0 {
                    uses[oldest] = nil
                }
            }
            if recent.count == Self.window {
                windowSum += Double(uses.count) / Double(Self.window)
                windows += 1
            }
        }
        tail = Array(recent)
    }

    /// One entry per date, oldest first: two counts of the same day add up. The last words are
    /// left out, so only for showing.
    static func merged(_ days: [VocabularyDay]) -> [VocabularyDay] {
        var merged: [Date: VocabularyDay] = [:]
        for day in days {
            var sum = merged[day.date] ?? VocabularyDay(date: day.date)
            sum.words += day.words
            sum.windowSum += day.windowSum
            sum.windows += day.windows
            sum.counts.merge(day.counts, uniquingKeysWith: +)
            merged[day.date] = sum
        }
        return merged.values.sorted { $0.date < $1.date }
    }

    /// Days out of dated texts (the Mac's history), oldest first.
    static func days(of texts: [(date: Date, text: String)], analyzer: VocabularyAnalyzer, calendar: Calendar) -> [VocabularyDay] {
        var days: [VocabularyDay] = []
        for item in texts.sorted(by: { $0.date < $1.date }) {
            let date = calendar.startOfDay(for: item.date)
            if days.last?.date != date {
                days.append(VocabularyDay(date: date))
            }
            days[days.count - 1].add(analyzer.words(in: item.text))
        }
        return days
    }
}
