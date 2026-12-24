import Foundation
import Testing
@testable import CaptyloMobile

struct AutocorrectTests {
    private final class Token {}

    private func correction(_ before: String, learned: Set<String> = []) throws -> String? {
        let url = try #require(Bundle(for: Token.self).url(forResource: "lexicon", withExtension: "bin"))
        let lexicon = try #require(Lexicon(url: url))
        let typed = try #require(Autocorrect.typed(before: before))
        return Autocorrect(lexicon: lexicon).guess(typed, learned: learned).correction
    }

    @Test(arguments: [
        ("zolw", "żółw"), ("Dzieki", "Dzięki"), ("wiec", "więc"), ("prosze", "proszę"),
        ("Nie wiem czy zdaze", "zdążę"), ("jetsem", "jestem"), ("Mieszkam w warszawa", "Warszawa"),
        ("teh", "the"), ("I dont", "don't"), ("I will come tomorow", "tomorrow"), ("so i think i", "I"),
    ])
    func fixesBothLanguages(before: String, expected: String) throws {
        #expect(try correction(before) == expected)
    }

    @Test(arguments: [
        "Cześć", "Mam na imię Dawid i", "że", "ze", "To jest the", "chick's", "SMS", "Spotkałem Kowalczewskiego",
        "iPhone", "OK", "don't", "spoko",
    ])
    func leavesRightWordsAlone(before: String) throws {
        #expect(try correction(before) == nil)
    }

    @Test func aLearnedWordStays() throws {
        #expect(try correction("zolw", learned: ["zolw"]) == nil)
    }

    @Test func offersTheUsersWordsFirst() throws {
        let url = try #require(Bundle(for: Token.self).url(forResource: "lexicon", withExtension: "bin"))
        let autocorrect = Autocorrect(lexicon: try #require(Lexicon(url: url)))
        let typed = Autocorrect.Typed(word: "Pro", context: [], startsSentence: true)
        let guess = autocorrect.guess(typed, usual: ["prototyp", "Prozac"])
        #expect(Array(guess.suggestions.prefix(2)) == ["Prototyp", "Prozac"])
        #expect(guess.suggestions.count == 3)
        // The correction does not change and stays in front.
        let fixed = autocorrect.guess(Autocorrect.Typed(word: "zolw", context: [], startsSentence: false), usual: ["zolwik"])
        #expect(fixed.correction == "żółw")
        #expect(fixed.suggestions.first == "żółw")
    }

    @Test func knowsWhichLettersComeNext() throws {
        let url = try #require(Bundle(for: Token.self).url(forResource: "lexicon", withExtension: "bin"))
        let autocorrect = Autocorrect(lexicon: try #require(Lexicon(url: url)))
        for (word, letter) in [("przykła", "d"), ("becau", "s")] {
            let odds = try #require(autocorrect.nextLetters(after: word, context: []))
            #expect(try #require(odds[letter]) > 0.8)
            #expect(try #require(odds["x"]) > 0)
        }
        #expect(autocorrect.nextLetters(after: "xqzw", context: []) == nil)
    }

    @Test func findsTheWordBeforeTheCursor() {
        #expect(Autocorrect.typed(before: "Ala ma „kota")?.word == "kota")
        #expect(Autocorrect.typed(before: "biało-czerwony")?.word == "czerwony")
        #expect(Autocorrect.typed(before: "Tak. nie")?.startsSentence == true)
        for before in [nil, "", "Ala ", "ala@example", "#tag", "www.przyklad", "a1b", "Ala."] as [String?] {
            #expect(Autocorrect.typed(before: before) == nil, "\(before ?? "nil")")
        }
    }
}
