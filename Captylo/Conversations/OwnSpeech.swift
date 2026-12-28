import Foundation

/// Finds the user's own lines in a transcript with speaker labels. Pure.
enum OwnSpeech {
    struct Line: Sendable, Equatable {
        var speaker: String
        var text: String
    }

    /// The user's lines, one per row. A label counts when it holds every word of the user's name
    /// ("Jan Nowak (Firma)"); "Speaker 0" never does, so unsigned speech is left out, not guessed.
    static func text(of lines: [Line], name: String) -> String {
        let own = words(name)
        guard !own.isEmpty else { return "" }
        return lines
            .filter { own.isSubset(of: words($0.speaker)) }
            .map { $0.text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Lines of "[12:34] Name: text"; a row without a time continues the one before it.
    static func lines(ofTimedTranscript transcript: String) -> [Line] {
        var lines: [Line] = []
        for row in transcript.split(separator: "\n") {
            if let match = row.wholeMatch(of: #/\[[\d:]+\] (.+?): (.*)/#) {
                lines.append(Line(speaker: String(match.1), text: String(match.2)))
            } else if !lines.isEmpty {
                lines[lines.count - 1].text += " " + row
            }
        }
        return lines
    }

    private static func words(_ name: String) -> Set<String> {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacing("ł", with: "l")
        return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}
