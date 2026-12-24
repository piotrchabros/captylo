import Foundation

/// The words the user types most, so the bar offers them first. Counts only, no sentences; they
/// stay in the keyboard's own storage on the phone. The order is a moving average without a hard
/// window: a use counts whole today, half after 30 days and an eighth after 90, so new habits
/// rise fast and no word drops out from one day to the next.
struct WordHabits: Codable, Equatable, Sendable {
    struct Habit: Codable, Equatable, Sendable {
        /// As the user writes it ("Captylo").
        var word: String
        /// All uses, to tell a habit from a slip.
        var uses: Int
        /// The faded uses, for the order.
        var weight: Double
        /// When `weight` was right; it fades from then on.
        var date: Date
        /// In the word list. Others may be typing mistakes and need more uses.
        var isKnown: Bool
    }

    static let limit = 2_000
    static let halfLife: TimeInterval = 30 * 24 * 3_600
    static let usesOfKnown = 2
    static let usesOfUnknown = 3
    /// Two uses 90 days ago; anything weaker is no habit any more.
    static let leastWeight = 0.25

    /// By the word in lower case.
    private(set) var habits: [String: Habit] = [:]

    /// - Parameter startsSentence: a capital there says nothing about the word's spelling.
    mutating func add(_ word: String, isKnown: Bool, startsSentence: Bool, now: Date = .now) {
        guard (2...24).contains(word.count), Lexicon.key(word)?.isEmpty == false else { return }
        let id = word.lowercased()
        let old = habits[id]
        let spelling = startsSentence ? old?.word ?? id : word
        habits[id] = Habit(
            word: spelling, uses: (old?.uses ?? 0) + 1, weight: (old.map { Self.weight($0, now) } ?? 0) + 1,
            date: now, isKnown: isKnown
        )
        if habits.count > Self.limit {
            // A tenth at once, so this does not run at every new word.
            let kept = habits.sorted { Self.weight($0.value, now) > Self.weight($1.value, now) }.prefix(Self.limit * 9 / 10)
            habits = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
    }

    /// Takes one use back: the user undid the correction that put the word in.
    mutating func remove(_ word: String, now: Date = .now) {
        let id = word.lowercased()
        guard var habit = habits[id] else { return }
        habit.uses -= 1
        habit.weight = max(0, Self.weight(habit, now) - 1)
        habit.date = now
        habits[id] = habit.uses > 0 ? habit : nil
    }

    /// The usual words that go on from `typed`, or only add Polish letters to it, the most used
    /// first.
    func matches(_ typed: String, limit: Int = 2, now: Date = .now) -> [String] {
        guard let key = Lexicon.key(typed), !key.isEmpty else { return [] }
        let lower = typed.lowercased()
        // Someone who typed "ą" meant it.
        let isPlain = !lower.contains { "ąćęłńóśźż".contains($0) }
        return habits.compactMap { id, habit -> (word: String, weight: Double)? in
            guard id != lower || habit.word != id, isPlain || id.hasPrefix(lower),
                  let own = Lexicon.key(id), own.starts(with: key) else { return nil }
            let weight = Self.weight(habit, now)
            guard habit.uses >= (habit.isKnown ? Self.usesOfKnown : Self.usesOfUnknown), weight >= Self.leastWeight else { return nil }
            return (habit.word, weight)
        }
        .sorted { ($0.weight, $1.word) > ($1.weight, $0.word) }
        .prefix(limit).map(\.word)
    }

    private static func weight(_ habit: Habit, _ now: Date) -> Double {
        habit.weight * pow(0.5, max(0, now.timeIntervalSince(habit.date)) / halfLife)
    }
}
