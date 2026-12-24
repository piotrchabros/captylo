import Foundation

/// Bilingual autocorrect: Polish and English at once, leaning to the language of the words
/// before. It adds missing Polish letters ("zolw" -> "żółw") and fixes one slip per word (a
/// neighbouring key, two letters swapped, one too many or missing). A word it knows is changed
/// only when a form with Polish letters is far more common.
struct Autocorrect: Sendable {
    struct Guess: Equatable, Sendable {
        /// Replaces the word at the next space or mark; nil leaves it.
        var correction: String?
        /// For the bar: the correction or completions, best first, without the typed word.
        var suggestions: [String] = []
    }

    /// The word being typed and what stands around it.
    struct Typed: Equatable, Sendable {
        var word: String
        /// Up to five words before it, for the language.
        var context: [String]
        var startsSentence: Bool
    }

    private struct Candidate {
        var word: String
        var score: Double
    }

    /// How much more common the form with Polish letters must be to replace a known word.
    var knownMargin = 0.6
    /// The least score of a correction for an unknown word.
    var threshold = 2.6
    /// The same for a word that lacks only Polish letters, a much surer guess.
    var accentThreshold = 1.2
    /// The cost of each added Polish letter.
    var accentStep = 0.05

    let lexicon: Lexicon

    init(lexicon: Lexicon) {
        self.lexicon = lexicon
    }

    // MARK: Finding the word

    /// The word right before the cursor; nil after a space or a mark, in numbers, addresses,
    /// @names and #tags.
    static func typed(before: String?) -> Typed? {
        guard let before, let last = before.last, isLetter(last) else { return nil }
        let run = before.reversed().prefix { !$0.isWhitespace }.reversed()
        let token = String(run)
        guard !token.contains(where: { "@#/\\_=".contains($0) || $0.isNumber }) else { return nil }
        let word = String(token.reversed().prefix { isLetter($0) || isApostrophe($0) }.reversed())
        let rest = token.dropLast(word.count)
        // "www.przy": a mark other than an opening one or a hyphen glued to the word.
        guard rest.last.map({ "\"„“«([{'-–—".contains($0) }) ?? true else { return nil }
        let trimmed = word.drop(while: isApostrophe)
        guard !trimmed.isEmpty else { return nil }
        let text = before.dropLast(token.count)
        let context = text.suffix(120).split { !isLetter($0) && !isApostrophe($0) }.suffix(5).map(String.init)
        let startsSentence = rest.isEmpty && TypingState.capitalizes(String(text), .sentences)
        return Typed(word: String(trimmed), context: context, startsSentence: startsSentence)
    }

    static func isLetter(_ character: Character) -> Bool {
        character.isLetter
    }

    static func isApostrophe(_ character: Character) -> Bool {
        character == "'" || character == "’"
    }

    /// Whether the word is in the list, in this spelling (capitals aside).
    func knows(_ word: String) -> Bool {
        let word = word.trimmingCharacters(in: .punctuationCharacters.union(.symbols)).lowercased()
        guard let key = Lexicon.key(word), !key.isEmpty else { return false }
        return lexicon.entries(key).contains { $0.word.lowercased() == word }
    }

    // MARK: Guessing

    /// - Parameter usual: the user's own frequent words that fit (`WordHabits`), offered before
    ///   the list's words. They never decide the correction.
    func guess(_ typed: Typed, learned: Set<String> = [], usual: [String] = [], limit: Int = 3) -> Guess {
        let word = typed.word
        guard let key = Lexicon.key(word), !key.isEmpty, key.count <= 24 else { return Guess() }
        let style = Style(word)
        guard style != .mixed else { return Guess() }
        let lean = lean(typed.context)
        let isLearned = learned.contains(word.lowercased())

        let lower = word.lowercased().replacingOccurrences(of: "’", with: "'")
        let accents = lower.filter { Self.polishLetters.contains($0) }
        let same = lexicon.entries(key)

        // The same letters: Polish ones added, an apostrophe, or the word's own capital.
        var known: Double?
        var candidates: [Candidate] = []
        for entry in same {
            let value = score(entry, lean)
            if entry.word == lower {
                known = value
            } else if entry.word.lowercased() == lower {
                // "warszawa" is "Warszawa", and "i" is "I" among English words, hence the small
                // bonus; written with a capital it is right as it stands.
                if style == .lower {
                    candidates.append(Candidate(word: entry.word, score: value + 0.2))
                } else {
                    known = max(known ?? value, value)
                }
            } else {
                candidates.append(Candidate(word: entry.word, score: value - accentCost(entry.word, typed: accents)))
            }
        }
        let isName = style == .capitals || (style == .first && !typed.startsSentence)
        if isName {
            // A name or an acronym is spelled the way the user wants, but may lack Polish letters.
            candidates.removeAll { !$0.word.contains(where: Self.polishLetters.contains) }
        }
        candidates.removeAll { $0.score < accentThreshold }
        let lacksOnlyAccents = !candidates.isEmpty
        // A common word with the same letters is the answer ("dzieki"); a rare one competes
        // with the slips ("trafic": "traffic", not "trafić").
        let isSettled = candidates.contains { $0.score >= 3.3 }
        if !isName, known == nil, !isSettled, key.count > 2 {
            candidates += slips(key, lean).map {
                Candidate(word: $0.word, score: $0.score - accentCost($0.word, typed: accents) - (lacksOnlyAccents ? 1 : 0))
            }
        }
        candidates.sort { $0.score > $1.score }

        var correction: String?
        // "chick's": any word can take an ending after an apostrophe.
        let needed = known.map { $0 + knownMargin } ?? (lacksOnlyAccents ? accentThreshold : threshold)
        if !isLearned, !lower.contains("'"), let best = candidates.first, best.score >= needed {
            correction = best.word
        }

        var suggestions = candidates.filter { $0.score >= accentThreshold }.map(\.word)
        if key.count >= 2 {
            suggestions += lexicon.completions(key, limit: 12) { score(polish: $0, english: $1, lean) }
                .map(\.word)
                .filter { accents.isEmpty || $0.lowercased().hasPrefix(lower) }
        }
        suggestions.insert(contentsOf: usual, at: 0)
        if let correction {
            suggestions.insert(correction, at: 0)
        }
        var seen: Set<String> = [word]
        let shown = suggestions.map { style.apply(to: $0) }.filter { seen.insert($0).inserted }
        return Guess(correction: correction.map { style.apply(to: $0) }, suggestions: Array(shown.prefix(limit)))
    }

    // MARK: The next letter

    /// How likely each letter comes next in the word being typed ("" before its first letter),
    /// for `KeyLayout.index(at:odds:)`. Nil when no known word goes on from here: then only the
    /// place of the tap counts.
    func nextLetters(after word: String, context: [String], start: (polish: [Double], english: [Double])? = nil) -> [String: Double]? {
        guard let key = Lexicon.key(word), !key.isEmpty || start != nil else { return nil }
        let next = key.isEmpty ? start! : lexicon.nextLetters(key)
        let lean = lean(context)
        let counts = zip(next.polish, next.english).map { $0 * pow(10, lean) + $1 * pow(10, -lean) }
        let total = counts.reduce(0, +)
        guard total > 0 else { return nil }
        // A share for every letter, since names and slang are in no list.
        var odds: [String: Double] = [:]
        for (index, count) in counts.enumerated() {
            let letter = String(UnicodeScalar(UInt8(ascii: "a") + UInt8(index)))
            odds[letter] = (1 - Self.surprise) * count / total + Self.surprise / 26
        }
        return odds
    }

    private static let surprise = 0.1

    private static let polishLetters: Set<Character> = Set("ąćęłńóśźż")

    /// Someone who typed "ą" meant it: a word without it is unlikely. Added letters cost
    /// little, just enough to prefer "duża" to "dużą" for "duza".
    private func accentCost(_ word: String, typed: String) -> Double {
        var missing = word.lowercased().filter { Self.polishLetters.contains($0) }
        var cost = 0.0
        for letter in typed {
            if let index = missing.firstIndex(of: letter) {
                missing.remove(at: index)
            } else {
                cost += 1.5
            }
        }
        return cost + accentStep * Double(missing.count)
    }

    /// -1 (English)...1 (Polish), from the words before; 0 without any.
    private func lean(_ context: [String]) -> Double {
        let votes = context.compactMap { word -> Double? in
            guard let key = Lexicon.key(word), !key.isEmpty else { return nil }
            let entries = lexicon.entries(key)
            let polish = entries.compactMap(\.polish).max() ?? 0
            let english = entries.compactMap(\.english).max() ?? 0
            guard polish > 0 || english > 0 else { return nil }
            return max(-1, min(1, (polish - english) / 2))
        }
        guard !votes.isEmpty else { return 0 }
        return votes.reduce(0, +) / Double(votes.count)
    }

    private func score(_ entry: Lexicon.Entry, _ lean: Double) -> Double {
        score(polish: entry.polish, english: entry.english, lean)
    }

    private func score(polish: Double?, english: Double?, _ lean: Double) -> Double {
        max(polish.map { $0 + lean } ?? -10, english.map { $0 - lean } ?? -10)
    }

    // MARK: Slips

    /// Words one slip away. The cost says how unlikely the slip is.
    private func slips(_ key: [UInt8], _ lean: Double) -> [Candidate] {
        var costs: [[UInt8]: Double] = [:]
        func add(_ candidate: [UInt8], _ cost: Double) {
            costs[candidate] = min(costs[candidate] ?? .infinity, cost)
        }
        let alphabet = UInt8(ascii: "a")...UInt8(ascii: "z")
        for index in key.indices {
            // The first letter is rarely wrong.
            let first = index == 0 ? 0.8 : 0
            var removed = key
            removed.remove(at: index)
            let isDouble = index > 0 && key[index - 1] == key[index]
            add(removed, (isDouble ? 0.6 : 1.3) + first)
            if index + 1 < key.count, key[index] != key[index + 1] {
                var swapped = key
                swapped.swapAt(index, index + 1)
                add(swapped, 0.8 + first)
            }
            for letter in alphabet where letter != key[index] {
                var replaced = key
                replaced[index] = letter
                add(replaced, (Self.areNeighbours(letter, key[index]) ? 0.9 : 2.2) + first)
            }
        }
        for index in 0...key.count {
            for letter in alphabet {
                var inserted = key
                inserted.insert(letter, at: index)
                let isDouble = index > 0 && key[index - 1] == letter
                add(inserted, (isDouble ? 0.8 : 1.3) + (index == 0 ? 0.8 : 0))
            }
        }
        // Short words have too many neighbours to guess from one slip.
        let short = key.count == 3 ? 1.5 : key.count == 4 ? 0.7 : 0
        return costs.flatMap { candidate, cost in
            lexicon.entries(candidate).map { Candidate(word: $0.word, score: score($0, lean) - cost - short) }
        }
    }

    private static let rows: [[UInt8]] = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { Array($0.utf8) }
    private static let places: [UInt8: (x: Double, y: Double)] = {
        var places: [UInt8: (x: Double, y: Double)] = [:]
        for (y, row) in rows.enumerated() {
            for (x, letter) in row.enumerated() {
                places[letter] = (Double(x) + [0, 0.5, 1.5][y], Double(y))
            }
        }
        return places
    }()

    static func areNeighbours(_ one: UInt8, _ other: UInt8) -> Bool {
        guard let a = places[one], let b = places[other] else { return false }
        return abs(a.x - b.x) <= 1 && abs(a.y - b.y) <= 1
    }

    // MARK: Capitals

    private enum Style {
        case lower, first, capitals, mixed

        init(_ word: String) {
            let letters = word.filter(\.isLetter)
            if !letters.contains(where: \.isUppercase) {
                self = .lower
            } else if letters.count > 1, letters.allSatisfy(\.isUppercase) {
                self = .capitals
            } else if letters.first?.isUppercase == true, !letters.dropFirst().contains(where: \.isUppercase) {
                self = .first
            } else {
                self = .mixed
            }
        }

        func apply(to word: String) -> String {
            switch self {
            case .lower, .mixed: return word
            case .first: return word.prefix(1).uppercased() + word.dropFirst()
            case .capitals: return word.uppercased()
            }
        }
    }
}
