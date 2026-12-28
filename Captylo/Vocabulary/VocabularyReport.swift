import Foundation

/// Everything "Bogactwo słów" shows for a range of days, on the Mac and on iOS. Pure.
struct VocabularyReport: Sendable, Equatable {
    /// Ranges offered by the picker, in days.
    static let ranges = [7, 30, 60, 90]
    /// A word is worth replacing from this many uses in the range.
    static let suggestionThreshold = 3
    static let suggestionLimit = 5
    static let topLimit = 10
    /// Variants shown for one word, as long as it has that many left.
    static let variantLimit = 4
    /// Popular variants to learn before the rare ones move to the front.
    static let popularGoal = 2

    struct Point: Sendable, Equatable, Identifiable {
        var date: Date
        /// 0...1
        var variation: Double
        var words: Int
        var topWord: String?
        var topCount: Int

        var id: Date { date }
    }

    struct DayCount: Sendable, Equatable, Identifiable {
        var date: Date
        var count: Int

        var id: Date { date }
    }

    struct TopWord: Sendable, Equatable, Identifiable {
        var key: String
        var count: Int

        var id: String { key }
        var word: String { VocabularyWord.lemma(key) }
    }

    /// A word used often and the words that could stand in for it, none of them used yet.
    struct Suggestion: Sendable, Equatable, Identifiable {
        var word: TopWord
        var alternatives: [Synonyms.Alternative]

        var id: String { word.key }
    }

    struct Learning: Sendable, Equatable, Identifiable {
        var word: LearningWord
        /// Uses since the word was picked.
        var uses: Int

        var id: String { word.key }
        var isLearned: Bool { uses >= LearningWord.goal }
    }

    /// First day of the range and the end of today: the chart's X axis.
    var span: ClosedRange<Date>
    /// Days with dictation once there were 2000 words to measure, oldest first.
    var points: [Point] = []
    /// Of the last 2000 words, 0...1.
    var variation: Double?
    /// Words said so far while there are fewer than 2000 to measure.
    var measuredWords = 0
    /// Against the last measure before the range, -1...1.
    var change: Double?
    var words = 0
    /// Different content words in the whole range: one used on many days counts once.
    var different = 0
    /// Different content words of every day in the range, 0 on days without dictation, oldest first.
    var dailyDifferent: [DayCount] = []
    var topWords: [TopWord] = []
    var suggestions: [Suggestion] = []
    var learning: [Learning] = []

    init(
        days: [VocabularyDay],
        range: Int,
        learning: [LearningWord] = [],
        hidden: Set<String> = [],
        synonyms: Synonyms,
        now: Date,
        calendar: Calendar
    ) {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: 1 - range, to: today) ?? today
        span = start...(calendar.date(byAdding: .day, value: 1, to: today) ?? now)

        let current = days.filter { $0.date >= start && $0.date <= today }.sorted { $0.date < $1.date }
        points = current.compactMap { day in
            guard let variation = day.variation else { return nil }
            let top = day.top
            return Point(
                date: day.date,
                variation: variation,
                words: day.words,
                topWord: top.map { VocabularyWord.lemma($0.key) },
                topCount: top?.count ?? 0
            )
        }
        words = current.reduce(0) { $0 + $1.words }
        let measured = days.filter { $0.date <= today }.sorted { $0.date < $1.date }
        variation = measured.last { $0.variation != nil }?.variation
        measuredWords = measured.last { $0.windowWords != nil }?.windowWords ?? 0
        if let variation, let before = measured.last(where: { $0.date < start && $0.variation != nil })?.variation {
            change = variation - before
        }

        let counts = Self.counts(of: current)
        different = counts.count
        let differentByDate = Dictionary(current.map { ($0.date, $0.counts.count) }, uniquingKeysWith: max)
        dailyDifferent = (0..<range).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { DayCount(date: $0, count: differentByDate[$0] ?? 0) }
        }
        let ranked = counts.map { TopWord(key: $0.key, count: $0.value) }
            .sorted { ($1.count, $0.key) < ($0.count, $1.key) }
        topWords = Array(ranked.prefix(Self.topLimit))

        let picked = Set(learning.map(\.key))
        let allCounts = Self.counts(of: days)
        suggestions = Array(
            ranked.lazy
                .filter { $0.count >= Self.suggestionThreshold && !hidden.contains($0.key) }
                .compactMap { word -> Suggestion? in
                    let fresh = synonyms[word.key].filter { counts[$0.key] == nil && !picked.contains($0.key) }
                    guard !fresh.isEmpty else { return nil }
                    let rareFirst = Self.knowsPopular(synonyms[word.key], counts: allCounts)
                    let ordered = fresh.filter { $0.isRare == rareFirst } + fresh.filter { $0.isRare != rareFirst }
                    return Suggestion(word: word, alternatives: Array(ordered.prefix(Self.variantLimit)))
                }
                .prefix(Self.suggestionLimit)
        )

        self.learning = learning.map { word in
            let since = calendar.startOfDay(for: word.addedAt)
            return Learning(word: word, uses: days.reduce(0) { $0 + ($1.date >= since ? $1.counts[word.key] ?? 0 : 0) })
        }
    }

    /// Whether enough of the popular variants are in use for the rare ones to come first.
    private static func knowsPopular(_ alternatives: [Synonyms.Alternative], counts: [String: Int]) -> Bool {
        let popular = alternatives.filter { !$0.isRare }
        let known = popular.filter { counts[$0.key, default: 0] >= LearningWord.goal }
        return known.count >= min(popularGoal, popular.count)
    }

    private static func counts(of days: [VocabularyDay]) -> [String: Int] {
        days.reduce(into: [:]) { $0.merge($1.counts, uniquingKeysWith: +) }
    }

    // MARK: Text

    /// In place of the chart.
    var progressText: String {
        String(localized: "Wariacja liczy się z ostatnich 2000 słów. Masz już \(measuredWords), więc dyktuj dalej, a pojawi się tu wykres.")
    }

    /// "78%"
    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(AppLocale.current))
    }

    /// "1 234"
    static func number(_ value: Int) -> String {
        value.formatted(.number.locale(AppLocale.current))
    }

    /// "+2,1 pkt proc." against the days before.
    static func changeText(_ change: Double) -> String {
        let points = (change * 100).formatted(
            .number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)).locale(AppLocale.current)
        )
        return String(localized: "\(points) pkt proc.")
    }
}
