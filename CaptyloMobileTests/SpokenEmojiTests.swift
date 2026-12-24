import Testing
@testable import CaptyloMobile

struct SpokenEmojiTests {
    @Test(arguments: [
        ("Do jutra, wink.", "Do jutra 😉"),
        ("Wink.", "😉"),
        ("Smiley", "🙂"),
        ("Dzięki. Smiley. Do jutra.", "Dzięki. 🙂 Do jutra."),
        ("Dzięki, smiley, wink.", "Dzięki 🙂 😉"),
        ("Super, kciuk w górę!", "Super 👍!"),
        ("Kocham cię, emoji serce.", "Kocham cię ❤️"),
        ("Happy birthday, cake emoji.", "Happy birthday 🎂"),
        ("Emotikonka, uśmiech.", "🙂"),
        ("See you, winky face emoji.", "See you 😉"),
    ])
    func writesEmoji(heard: String, expected: String) {
        #expect(SpokenEmoji.apply(heard) == expected)
    }

    @Test(arguments: [
        "Mam chore serce.", "She gave me a wink.", "Rozpalił ogień w kominku.", "Winkler dzwonił.", "Napisz do mnie, proszę.",
        "Wysłał mi emoji.", "Choinka stoi w salonie.",
    ])
    func leavesOrdinaryWords(text: String) {
        #expect(SpokenEmoji.apply(text) == text)
    }

    @Test func everyNameBelongsToOneEmoji() {
        let names = SpokenEmoji.all.flatMap { $0.phrases + $0.names }
        #expect(Set(names).count == names.count)
    }
}
