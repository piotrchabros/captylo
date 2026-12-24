import Foundation

/// Spoken names that become emoji in a take: "Do jutra, wink." -> "Do jutra 😉". Words that also
/// belong in ordinary sentences ("serce", "fire") need "emoji", "emotka" or "emotikonka" next to
/// them. The user's own go into the dictionary, whose rules run first.
enum SpokenEmoji {
    struct Item: Identifiable, Sendable {
        let emoji: String
        /// Enough said alone; the first one is shown in the app.
        let phrases: [String]
        /// Only after "emoji ..." or before "... emoji".
        let names: [String]

        var id: String { emoji }
        /// What the app's list shows.
        var example: String { phrases.first ?? "emoji \(names.first ?? "")" }
    }

    static let all: [Item] = [
        item("🙂", ["smiley", "smiley face", "smajlik", "smajli", "smajley", "uśmiechnięta buźka", "uśmiechnięta buzia"], ["uśmiech", "smile"]),
        item("😉", ["wink", "winky", "winky face", "winking face", "łink", "uink", "mrugająca buźka", "mrugająca buzia", "puszczam oczko"], ["oczko", "mrugnięcie"]),
        item("😂", ["płacząca ze śmiechu buźka", "laughing face"], ["śmiech", "laugh", "laughing"]),
        item("😢", ["smutna buźka", "smutna buzia", "sad face"], ["smutek", "smutny", "sad"]),
        item("😍", ["zakochana buźka", "heart eyes"], ["zakochany", "love"]),
        item("😘", ["buźka z całusem", "kissing face"], ["całus", "buziak", "kiss"]),
        item("🤔", ["zamyślona buźka", "thinking face"], ["myślę", "thinking"]),
        item("😎", ["buźka w okularach"], ["okulary", "cool"]),
        item("😡", ["zła buźka", "angry face"], ["złość", "zły", "angry"]),
        item("❤️", ["czerwone serduszko", "red heart"], ["serce", "serduszko", "heart"]),
        item("👍", ["kciuk w górę", "thumbs up"], ["kciuk", "okej", "ok"]),
        item("👎", ["kciuk w dół", "thumbs down"], []),
        item("🙏", ["złożone dłonie", "folded hands"], ["dziękuję", "proszę", "thanks", "please"]),
        item("👋", ["machająca dłoń", "waving hand"], ["pa pa", "cześć", "wave"]),
        item("💪", [], ["siła", "biceps", "muscle"]),
        item("👏", ["bijące brawo dłonie", "clapping hands"], ["brawo", "clap"]),
        item("🎉", [], ["impreza", "konfetti", "party"]),
        item("🎂", [], ["tort", "urodziny", "cake"]),
        item("🔥", [], ["ogień", "fire"]),
        item("🚀", [], ["rakieta", "rocket"]),
        item("✅", ["zielony ptaszek", "green check mark"], ["ptaszek", "check"]),
        item("🎄", [], ["choinka", "christmas tree"]),
    ]

    private static func item(_ emoji: String, _ phrases: [String], _ names: [String]) -> Item {
        Item(emoji: emoji, phrases: phrases, names: names)
    }

    private static let forms: [String: String] = {
        var forms: [String: String] = [:]
        for item in all {
            for word in item.phrases + item.names {
                for tag in tags {
                    forms["\(tag) \(word)"] = item.emoji
                    forms["\(word) \(tag)"] = item.emoji
                }
            }
            for phrase in item.phrases { forms[phrase] = item.emoji }
        }
        return forms
    }()
    private static let tags = ["emoji", "emotka", "emotikonka", "emotikona", "emotikon"]

    /// Group 1 is the space before (with the comma the model likes to put there), group 2 the
    /// phrase; the comma or period after it goes away. "a wink" and "the smiley" are words.
    private static let pattern: ICUPattern = {
        let phrases = forms.keys.sorted { ($0.count, $0) > ($1.count, $1) }
            .map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: "[ ,:-]+") }
        return ICUPattern.fixed(
            #"((?:,?[ \t]+)?)(?<![\p{L}\p{N}])(?<!(?<!\p{L})(?:a|the) )("# + phrases.joined(separator: "|")
                + #")(?![\p{L}\p{N}])(?:[.,](?=\s|$))?"#,
            options: .caseInsensitive
        )
    }()

    static func apply(_ text: String) -> String {
        pattern.rewrite(text) { match, source in
            let heard = source.substring(with: match.range(at: 2)).lowercased()
                .split { " ,:-".contains($0) }.joined(separator: " ")
            guard let emoji = forms[heard] else { return source.substring(with: match.range) }
            return (match.range(at: 1).length > 0 ? " " : "") + emoji
        }
    }
}
