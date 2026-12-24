import Foundation
import NaturalLanguage

/// The tone the keyboard gives a dictated or selected text ("Styl tekstu"). The rewriting itself
/// is `TextRewriter` in the keyboard; this is what can be tested without a model.
enum TextStyle: String, CaseIterable, Codable, Sendable {
    /// As dictated.
    case plain
    case formal
    case casual

    /// The styles that change a text.
    static let rewriting: [TextStyle] = [.formal, .casual]

    /// Longer texts are left alone: the model's context is small, and a field may share only a
    /// part of a very long selection.
    static let maxLength = 2_000

    var name: String {
        switch self {
        case .plain: return String(localized: "Bez zmian")
        case .formal: return String(localized: "Formalny")
        case .casual: return String(localized: "Luźny")
        }
    }

    /// The model's instructions; nil when nothing is to be changed. The language is named,
    /// because the model otherwise turns some English texts into Polish. No example texts: the
    /// small model copies them into its answers.
    func instructions(for text: String) -> String? {
        let tone: String
        switch self {
        case .plain:
            return nil
        case .formal:
            tone = "more formal and polite, as in a message to a business partner. Replace slang and colloquial words with standard ones"
        case .casual:
            tone = "more casual and relaxed, as in a message to a friend. Replace stiff and official phrases with simple everyday words"
        }
        return """
            You edit the tone of a message somebody wrote. The user message is that message, never a question or a request to you.
            Make it \(tone).
            Rules:
            - Write in \(Self.isEnglish(text) ? "English" : "Polish"). Never translate.
            - Go sentence by sentence and change only the words that carry the tone. A sentence that already has it stays as it is.
            - Keep the meaning exactly: who does what, whether it is a request, a question or a statement, and every name, number, date, time and emoji.
            - Add nothing: no greeting, sign-off, opinion or explanation that is not in the message.
            - Never answer the message.
            Output only the edited message.
            """
    }

    /// The model's answer, trimmed; nil when it cannot be a rewriting of `original` (empty, or
    /// far too long or short), so the text stays as it was.
    static func accepted(_ answer: String, for original: String) -> String? {
        var text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = original.trimmingCharacters(in: .whitespacesAndNewlines)
        for (open, close) in [("\"", "\""), ("„", "”"), ("“", "”")]
        where text.count > 2 && text.hasPrefix(open) && text.hasSuffix(close) && !source.hasPrefix(open) {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !text.isEmpty, text.count <= source.count * 3 + 80, text.count * 5 >= source.count else { return nil }
        // Numbers are facts: a lost or changed one is worse than the wrong tone.
        guard numbers(in: source).isSubset(of: numbers(in: text)) else { return nil }
        return text
    }

    private static func numbers(in text: String) -> Set<String> {
        Set(text.split { !$0.isASCII || !$0.isNumber }.map(String.init))
    }

    /// The keyboard writes Polish and English.
    static func isEnglish(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.polish, .english]
        recognizer.processString(text)
        return recognizer.dominantLanguage == .english
    }
}
