import Foundation

/// One spoken word as "Bogactwo słów" counts it.
struct VocabularyWord: Sendable, Equatable {
    /// Language and base form, "pl:robić": the forms of one word count as one word.
    var key: String
    /// Worth showing and replacing: not a function word ("i", "the") and not a name.
    var isContent: Bool

    static func key(_ lemma: String, _ language: String) -> String {
        "\(language):\(lemma)"
    }

    /// The base form in a key.
    static func lemma(_ key: String) -> String {
        String(key[(key.firstIndex(of: ":").map(key.index(after:)) ?? key.startIndex)...])
    }
}

/// Turns a dictated text into counted words, Polish and English, on the device.
struct VocabularyAnalyzer: Sendable {
    let polish: LemmaTable
    let english: LemmaTable
    let synonyms: Synonyms

    /// The data files of the app's bundle.
    static func bundled(in bundle: Bundle = .main) -> VocabularyAnalyzer? {
        guard let polishURL = bundle.url(forResource: "lemmas-pl", withExtension: "txt"),
              let englishURL = bundle.url(forResource: "lemmas-en", withExtension: "txt"),
              let polish = LemmaTable(url: polishURL),
              let english = LemmaTable(url: englishURL)
        else { return nil }
        var synonyms = Synonyms()
        for language in ["pl", "en"] {
            if let url = bundle.url(forResource: "synonyms-\(language)", withExtension: "txt"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                synonyms.add(text, language: language)
            }
        }
        return VocabularyAnalyzer(polish: polish, english: english, synonyms: synonyms)
    }

    /// The words of one take in the order they were said. Numbers are left out.
    func words(in text: String) -> [VocabularyWord] {
        let tokens = Self.tokens(in: text)
        let entries = tokens.map { token in
            (token: token, polish: entry(for: token, in: polish), english: entry(for: token, in: english))
        }
        // One language per take, because short words exist in both ("to", "do", "a").
        let isEnglish = entries.count { $0.english != nil } > entries.count { $0.polish != nil }
        return entries.map { item in
            let polish = item.polish.map { ($0, "pl") }
            let english = item.english.map { ($0, "en") }
            if let (entry, language) = isEnglish ? english ?? polish : polish ?? english {
                return VocabularyWord(key: VocabularyWord.key(entry.lemma, language), isContent: !entry.isFunction)
            }
            let isName = item.token.first?.isUppercase == true
            return VocabularyWord(
                key: VocabularyWord.key(item.token.lowercased(), isEnglish ? "en" : "pl"),
                isContent: !isName && item.token.count > 2
            )
        }
    }

    private func entry(for token: String, in table: LemmaTable) -> LemmaTable.Entry? {
        let form = token.lowercased()
        if let entry = table.entry(for: form) { return entry }
        // "she's", "Anna's": the part before the apostrophe.
        guard let apostrophe = form.firstIndex(of: "'") else { return nil }
        return table.entry(for: String(form[..<apostrophe]))
    }

    static func tokens(in text: String) -> [String] {
        text.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty && !$0.contains(where: \.isNumber) }
    }
}
