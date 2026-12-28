import Foundation

/// Words to use instead of a common one, from the hand-written `Data/synonyms-<language>.txt`
/// ("ważny: istotny, kluczowy | doniosły"): popular ones first,
/// after the bar the ones known from books and papers. Every word there is a base form, so its use can be counted.
struct Synonyms: Sendable {
    struct Alternative: Sendable, Equatable, Hashable, Identifiable {
        /// As shown, "starać się".
        var text: String
        /// As counted, "pl:starać".
        var key: String
        /// Known from books and papers rather than from talk.
        var isRare = false

        var id: String { key }
    }

    private var alternatives: [String: [Alternative]] = [:]

    subscript(key: String) -> [Alternative] { alternatives[key] ?? [] }

    var isEmpty: Bool { alternatives.isEmpty }

    mutating func add(_ text: String, language: String) {
        for line in text.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let head = VocabularyWord.key(String(line[..<colon]), language)
            let levels = line[line.index(after: colon)...].split(separator: "|", omittingEmptySubsequences: false)
            alternatives[head] = levels.enumerated().flatMap { level, words in
                words.split(separator: ",").map { item in
                    let word = item.trimmingCharacters(in: .whitespaces)
                    let counted = word.split(separator: " ").first.map(String.init) ?? word
                    return Alternative(text: word, key: VocabularyWord.key(counted, language), isRare: level > 0)
                }
            }
        }
    }
}
