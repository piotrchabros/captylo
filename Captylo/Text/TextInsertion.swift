import Foundation

/// How a transcript joins the text before the cursor.
enum TextInsertion {
    private static let noSpaceAfter: Set<Character> = ["(", "[", "{", "„", "\"", "'", "«", "/", "-"]
    private static let noSpaceBefore: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "…"]

    /// The text to insert: trimmed, with one space in front when it continues a word.
    static func text(_ transcript: String, before: String?) -> String {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let last = before?.last else { return text }
        if last.isWhitespace || noSpaceAfter.contains(last) {
            return text
        }
        if let first = text.first, noSpaceBefore.contains(first) {
            return text
        }
        return " " + text
    }
}
