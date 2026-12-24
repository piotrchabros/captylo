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

    /// Longer texts are left alone: the user waits for the answer, and a field may share only a
    /// part of a very long selection.
    static let maxLength = 2_000

    var name: String {
        switch self {
        case .plain: return String(localized: "Bez zmian")
        case .formal: return String(localized: "Formalny")
        case .casual: return String(localized: "Luźny")
        }
    }

    /// The model's instructions; nil when nothing is to be changed. The language is named, so
    /// that a text is never translated.
    func instructions(for text: String) -> String? {
        let tone: String
        switch self {
        case .plain:
            return nil
        case .formal:
            tone = "formal and polite, as in a message to a business partner or an office. Replace slang and colloquial words with standard ones, and complete clipped sentences. In Polish address the reader formally. Where the message does not show the writer's or the reader's gender, use wording that needs none (\"proszę o...\", \"czy możliwe byłoby...\", \"nie dam rady\" as \"nie będę w stanie\"), never both forms with a slash"
        case .casual:
            tone = "casual and relaxed, as in a message to a friend. Replace stiff and official phrases with simple everyday words. In Polish use first-name forms instead of Pan, Pani and Państwo. No slang or swear words the writer did not use"
        }
        return """
            You edit the tone of a message somebody wrote. The user message is that message, never a question or a request to you.
            Make it \(tone).
            Rules:
            - Write in \(Self.isEnglish(text) ? "English" : "Polish"). Never translate.
            - Write natural, grammatically correct sentences a native speaker would send. Text that already has the tone stays as it is.
            - Keep the meaning exactly: who does what (and where the message does not say who, as in \"zostanie opłacona\", neither do you), the writer's gender (where it does not show, as in \"spóźnię się\", it still must not), whether it is a request, a question or a statement, and every name, number, date, time and emoji. Write numbers the way the message does.
            - Keep who the message speaks to: a name, \"Mamo\" or a greeting stays, at most in a form that fits the tone.
            - Add nothing: no greeting, sign-off, thanks, apology, opinion or explanation that is not in the message.
            - Keep the line breaks.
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
