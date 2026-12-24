import Foundation

/// Corrections said aloud, in Polish and English: "Umówmy się na dziewiątą. A nie, jednak na
/// dziesiątą." becomes "Umówmy się na dziesiątą.", and "zmień poprzednie zdanie na ..." replaces
/// the sentence, also one that is already in the field. Plain rules, so they run without a
/// network on the Mac and in the iOS keyboard, which compiles this file too. They change only the sentence right before the correction, and
/// when it is not clear what to replace, the words stay as they were said.
enum SpokenEdits {
    struct Edit: Equatable, Sendable {
        /// The end of the text before the cursor that goes away.
        var removed: String
        var inserted: String
    }

    /// Nil when the take holds no correction (then it is inserted as it is).
    static func edit(_ transcript: String, before: String?) -> Edit? {
        let before = before ?? ""
        let plain = TextInsertion.text(transcript, before: before)
        var text = before + plain
        var start = before.utf16.count
        var isEdited = false
        for _ in 0..<8 {
            guard let step = next(in: text, takeStart: before.utf16.count, from: start) else { break }
            if let changed = step.text {
                text = changed
                isEdited = true
            }
            start = step.end
        }
        guard isEdited else { return nil }
        // Whole words: the change starts after the last space both texts share.
        let shared = before.commonPrefix(with: text, options: .literal)
        let common = shared.count - shared.reversed().prefix { !$0.isWhitespace }.count
        return Edit(removed: String(before.dropFirst(common)), inserted: String(text.dropFirst(common)))
    }

    /// Whether the take holds a phrase that may correct something. Cheap, so the Mac reads the
    /// field only then.
    static func mayEdit(_ transcript: String) -> Bool {
        let range = NSRange(location: 0, length: transcript.utf16.count)
        return patterns.contains { $0.regex.firstMatch(in: transcript, range: range) != nil }
            // A take that starts with "jednak ..." corrects the text before it.
            || patterns.contains { $0.regex.firstMatch(in: ". " + transcript, range: NSRange(location: 0, length: range.length + 2)) != nil }
    }

    // MARK: Phrases

    private enum Rule {
        case replaceSentence, deleteSentence, replaceWords, sure, unsure
    }

    private static let gap = #"[\s,.!;:–-]+"#
    private static let slip = #"pomyłka|pomyliłem się|pomyliłam się|wróć|my mistake|i made a mistake|scratch that"#
    private static let more = #"jednak|czekaj|raczej|przepraszam|sorry|to znaczy|znaczy|miało być|miałem na myśli|miałam na myśli|wait|actually|i mean|i meant|make it|make that|rather|"# + slip
    private static let no = #"(?:(?:a|o|oj|ups|oh)[\s,]+)?(?:nie|no)"#
    private static let lead = "(?:(?:\(no)|ups|oops|\(more))\(gap))*"

    /// The commands start a sentence or follow a mark; group 1 (and 2) hold what the user wants.
    private static let commands: [(rule: Rule, pattern: String)] = [
        (.replaceSentence, #"(?:zmień|zamień|popraw|podmień) (?:to )?(?:poprzednie|ostatnie|tamto|to) zdanie na(?: takie)?[\s:,.…–-]+(\S.*)$"#),
        (.replaceSentence, #"(?:change|replace|correct) (?:the |my |that )?(?:last|previous) sentence (?:to|with|by)[\s:,.…–-]+(\S.*)$"#),
        (.deleteSentence, #"(?:usuń|skasuj|wykreśl|wymaż) (?:to )?(?:poprzednie|ostatnie|to) zdanie(?:[.!,]+\s*|\s*$)"#),
        (.deleteSentence, #"(?:delete|remove|erase|scratch) (?:the |my |that )?(?:last|previous) sentence(?:[.!,]+\s*|\s*$)"#),
        (.replaceWords, #"(?:zmień|zamień|podmień) ([^.,!?\n]{1,60}?) na ([^.,!?\n]{1,60})"#),
        (.replaceWords, #"(?:change|replace) ([^.,!?\n]{1,60}?) (?:to|with) ([^.,!?\n]{1,60})"#),
    ]
    private static let boundary = #"(?<=^|[.,;:!?…–\n-]|[.,;:!?…–-]\s)"#

    /// "a nie, jednak", "no, wait": sure enough even without a mark before.
    private static let sure: String = {
        let denial = "\(no)\(gap)(?:(?:\(more)|\(no))\(gap))*(?:\(more))"
        let admission = "(?:\(slip))(?:(?:\(gap)(?:\(more)|\(no)))+|(?=\\s?[,.!;:–-]))"
        let change = "(?:\(gap)(?:zmień|zamień|popraw|change) (?:to|it) (?:na|to))?"
        return #"(?<=^|\s)(?:"# + denial + "|" + admission + ")" + change + gap + #"(?=\S)"#
    }()

    /// Said alone these also start ordinary sentences, so they need a day or a number after.
    private static let unsure: String = {
        let words = "jednak|raczej|przepraszam|sorry|to znaczy|znaczy|ups|oops|i mean|i meant|actually|rather|make it|make that|zmień to na|change it to"
        return #"(?<=[.,;:!?…–-]\s)(?:a |ale |or )?(?:(?:"# + words + ")" + gap + ")+" + #"(?=\S)"#
    }()

    private static let patterns: [(rule: Rule, regex: NSRegularExpression)] = {
        var patterns = commands.map { command in
            (rule: command.rule, regex: regex(boundary + lead + command.pattern))
        }
        patterns.append((rule: .sure, regex: regex(sure)))
        patterns.append((rule: .unsure, regex: regex(unsure)))
        return patterns
    }()

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Fixed patterns, covered by the tests.
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }

    // MARK: One correction

    /// The first correction in the take: the changed text (nil when it stays) and where to go on.
    private static func next(in text: String, takeStart: Int, from start: Int) -> (text: String?, end: Int)? {
        let whole = text as NSString
        guard start < whole.length else { return nil }
        // The take starts a sentence of its own for the "^" of the patterns.
        let range = NSRange(location: start, length: whole.length - start)
        var first: (rule: Rule, match: NSTextCheckingResult)?
        for (rule, regex) in patterns {
            // Transparent bounds see the mark before the take, anchoring bounds match "^" at it.
            let options: NSRegularExpression.MatchingOptions = [.withTransparentBounds]
            guard let match = regex.firstMatch(in: text, options: options, range: range), match.range.length > 0 else { continue }
            if first.map({ match.range.location < $0.match.range.location }) ?? true {
                first = (rule, match)
            }
        }
        guard let (rule, match) = first else { return nil }
        let end = NSMaxRange(match.range)
        guard let sentence = Sentence(endingAt: whole.substring(to: match.range.location)) else { return (nil, end) }
        func group(_ index: Int) -> String {
            whole.substring(with: match.range(at: index)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        switch rule {
        case .replaceSentence:
            var wanted = capitalized(group(1).trimmingCharacters(in: CharacterSet(charactersIn: "„”\"")), like: sentence.body)
            if let last = wanted.last, !".!?…".contains(last) { wanted += sentence.mark }
            let changed = sentence.head + wanted
            return (changed, changed.utf16.count)
        case .deleteSentence:
            let changed = sentence.head
            return (changed + whole.substring(from: end), changed.utf16.count)
        case .replaceWords:
            guard let body = replaceWords(group(1), with: group(2), in: sentence.body) else { return (nil, end) }
            return join(sentence, body, rest: whole.substring(from: end))
        case .sure, .unsure:
            let tail = whole.substring(from: end)
            let stop = regexStop.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length))?.range.location
                ?? (tail as NSString).length
            let wanted = (tail as NSString).substring(to: stop)
            guard let body = align(wanted, in: sentence.body, isSure: rule == .sure) else { return (nil, end) }
            return join(sentence, body, rest: (tail as NSString).substring(from: stop))
        }
    }

    private static let regexStop = regex(#"[.!?…,;](?=\s|$)|\n"#)

    /// The corrected sentence with what the user said after the correction.
    private static func join(_ sentence: Sentence, _ body: String, rest: String) -> (text: String?, end: Int) {
        var rest = rest
        var changed = sentence.head + body
        if let mark = rest.first, ".!?…".contains(mark) {
            // A question stays one: "O piątej? Nie, jednak o szóstej."
            if sentence.mark == "?" || sentence.mark == "!" { rest = sentence.mark + rest.dropFirst() }
        } else if rest.isEmpty {
            rest = sentence.mark
        }
        let end = changed.utf16.count
        changed += rest
        return (changed, end)
    }

    /// The last sentence of a text.
    private struct Sentence {
        /// Everything before it.
        var head: String
        var body: String
        /// Its closing mark, "" when it has none.
        var mark = ""

        init?(endingAt text: String) {
            var text = text[...]
            while let last = text.last, last.isWhitespace || ",;:–-".contains(last) { text.removeLast() }
            while let last = text.last, ".!?…".contains(last) {
                mark = String(last)
                text.removeLast()
            }
            guard !text.isEmpty else { return nil }
            var start = text.startIndex
            var index = text.endIndex
            while index > text.startIndex {
                let before = text.index(before: index)
                let isEnd = text[before] == "\n"
                    || (text[before].isWhitespace && before > text.startIndex && ".!?…”\"".contains(text[text.index(before: before)])
                        && text[index...].contains { $0.isLetter })
                if isEnd {
                    start = index
                    break
                }
                index = before
            }
            head = String(text[..<start])
            body = String(text[start...])
            guard body.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        }
    }

    // MARK: What to replace

    /// "zamień dziewiątą na dziesiątą": only words that are really there.
    private static func replaceWords(_ old: String, with new: String, in body: String) -> String? {
        let pattern = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: old) + #"(?![\p{L}\p{N}])"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.matches(in: body, range: NSRange(location: 0, length: body.utf16.count)).last,
              let range = Range(match.range, in: body) else { return nil }
        let wanted = range.lowerBound == body.startIndex ? capitalized(new, like: body) : new
        return body.replacingCharacters(in: range, with: wanted)
    }

    private struct Word {
        var text: String
        /// Lowercase without marks.
        var plain: String
        var topic: Topic?
        var isPreposition: Bool

        init(_ text: String) {
            self.text = text
            plain = text.lowercased().trimmingCharacters(in: .punctuationCharacters)
            topic = Topic(plain)
            isPreposition = SpokenEdits.prepositions.contains(plain)
        }

        /// The marks after the word: a phrase does not go on past them.
        var ending: String { String(text.reversed().prefix { $0.isPunctuation }.reversed()) }
    }

    private static func align(_ wanted: String, in body: String, isSure: Bool) -> String? {
        var new = wanted.split(separator: " ").map { Word(String($0)) }
        var old = body.split(separator: " ").map { Word(String($0)) }
        guard let first = new.first, !new.contains(where: { ["nie", "not", "don't"].contains($0.plain) }) else { return nil }
        if first.isPreposition { new[0] = Word(first.text.lowercased()) }
        let startsBody = old.first
        guard alignTopics(new, &old) || (isSure && alignPhrase(new, &old)) else { return nil }
        let result = old.map(\.text).joined(separator: " ")
        return startsBody.map { capitalized(result, like: $0.text) } ?? result
    }

    /// Days, hours, numbers: each takes the place of the last one of its kind.
    private static func alignTopics(_ new: [Word], _ old: inout [Word]) -> Bool {
        var words = old
        var index = 0
        /// Where a part goes that has nothing to replace: "w piątek" -> "w sobotę o ósmej".
        var insertion: Int?
        while index < new.count {
            let start = index
            if new[index].isPreposition { index += 1 }
            guard index < new.count, let topic = new[index].topic else {
                // "sześć osób": the same words after the number stay.
                guard let place = insertion else { return false }
                let rest = new[start...]
                guard place + rest.count <= words.count,
                      zip(rest, words[place...]).allSatisfy({ $0.plain == $1.plain }) else { return false }
                break
            }
            let core = index
            while index < new.count, new[index].topic == topic { index += 1 }
            let part = Array(new[start..<index])
            let preposition = core > start ? base(new[start].plain) : nil
            let places = words.indices.filter { words[$0].topic == topic }
            let match = places.last { preposition != nil && $0 > 0 && base(words[$0 - 1].plain) == preposition } ?? places.last
            guard let match else {
                guard let place = insertion else { return false }
                let ending = words[place - 1].ending
                if !ending.isEmpty { words[place - 1] = Word(String(words[place - 1].text.dropLast(ending.count))) }
                words.insert(contentsOf: with(part, ending), at: place)
                insertion = place + part.count
                continue
            }
            var low = match
            while low > 0, words[low - 1].topic == topic, words[low - 1].ending.isEmpty { low -= 1 }
            // "w piątek" -> "jutro" drops the "w"; "w piątek" -> "sobotę" keeps it.
            if low > 0, words[low - 1].isPreposition, preposition != nil || Topic.adverbs.contains(new[core].plain) { low -= 1 }
            words.replaceSubrange(low...match, with: with(part, words[match].ending))
            insertion = low + part.count
        }
        old = words
        return true
    }

    /// "z Anią w kawiarni", "z Tomkiem": the phrase that starts with the same word.
    private static func alignPhrase(_ new: [Word], _ old: inout [Word]) -> Bool {
        guard (2...6).contains(new.count),
              let start = old.lastIndex(where: { base($0.plain) == base(new[0].plain) }) else { return false }
        var prepositions = new.dropFirst().filter(\.isPreposition).count
        var end = start + 1
        while end < old.count, end - start < new.count, old[end - 1].ending.isEmpty {
            if old[end].isPreposition {
                if prepositions == 0 { break }
                prepositions -= 1
            }
            end += 1
        }
        guard end - start >= 2, new.count <= end - start + 1 else { return false }
        old.replaceSubrange(start..<end, with: with(new, old[end - 1].ending))
        return true
    }

    private static func with(_ words: [Word], _ ending: String) -> [Word] {
        guard let last = words.last, !ending.isEmpty else { return words }
        return words.dropLast() + [Word(last.text + ending)]
    }

    private static func capitalized(_ text: String, like model: String) -> String {
        guard model.first?.isUppercase == true else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Words

    private static let prepositions: Set<String> = [
        "na", "w", "we", "o", "z", "ze", "do", "od", "u", "przy", "przed", "po", "za", "nad", "pod", "dla", "bez", "przez", "około", "koło",
        "at", "on", "in", "to", "for", "with", "by", "from", "until", "till", "around", "after", "before", "about",
    ]

    private static func base(_ word: String) -> String {
        word == "we" ? "w" : word == "ze" ? "z" : word
    }

    /// Kinds of words that can stand for each other.
    private enum Topic {
        case day, month, partOfDay, number

        static let adverbs: Set<String> = ["dziś", "dzisiaj", "jutro", "pojutrze", "wczoraj", "today", "tomorrow", "yesterday", "rano", "wieczorem"]

        private static let days: Set<String> = [
            "poniedziałek", "poniedziałku", "wtorek", "wtorku", "środa", "środę", "środy", "środzie", "czwartek", "czwartku",
            "piątek", "piątku", "sobota", "sobotę", "soboty", "sobocie", "niedziela", "niedzielę", "niedzieli",
            "dziś", "dzisiaj", "jutro", "jutra", "pojutrze", "wczoraj",
            "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "today", "tomorrow", "yesterday",
        ]
        private static let months: Set<String> = [
            "stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia", "września", "października", "listopada", "grudnia",
            "styczniu", "lutym", "marcu", "kwietniu", "maju", "czerwcu", "lipcu", "sierpniu", "wrześniu", "październiku", "listopadzie", "grudniu",
            "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december",
        ]
        private static let partsOfDay: Set<String> = ["rano", "wieczorem", "am", "pm", "a.m", "p.m"]
        /// Whole words, then stems with an ordinal's or a case's ending.
        private static let numbers: Set<String> = [
            "jeden", "jedna", "jedno", "jedną", "dwa", "dwie", "dwóch", "trzy", "trzech", "cztery", "czterech", "pięć", "pięciu", "sześć", "sześciu",
            "siedem", "siedmiu", "osiem", "ośmiu", "dziewięć", "dziewięciu", "dziesięć", "dziesięciu", "sto", "dwieście", "trzysta", "tysiąc", "tysiące", "tysięcy",
            "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen",
            "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand",
        ]
        private static let stems = [
            "pierwsz", "drug", "trzeci", "czwart", "piąt", "szóst", "siódm", "ósm", "dziewiąt", "dziesiąt", "jedenast", "dwunast", "trzynast",
            "czternast", "piętnast", "szesnast", "siedemnast", "osiemnast", "dziewiętnast", "dwudziest", "trzydziest", "czterdziest", "pięćdziesiąt",
        ]
        private static let endings: Set<String> = ["", "a", "ą", "e", "y", "i", "ej", "ego", "emu", "ym", "im", "ą", "ie", "u", "ka", "ga", "gą", "go", "giej"]

        init?(_ word: String) {
            if Self.days.contains(word) {
                self = .day
            } else if Self.months.contains(word) {
                self = .month
            } else if Self.partsOfDay.contains(word) {
                self = .partOfDay
            } else if word.first?.isNumber == true || Self.numbers.contains(word)
                || word == "trzydzieści" || word == "dwadzieścia" || word == "czterdzieści"
                || Self.stems.contains(where: { word.hasPrefix($0) && Self.endings.contains(String(word.dropFirst($0.count))) }) {
                self = .number
            } else {
                return nil
            }
        }
    }
}
