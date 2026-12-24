import Testing
@testable import CaptyloMobile

struct SpokenEditsTests {
    /// The field's text after the take.
    private func result(_ take: String, before: String = "") -> String {
        guard let edit = SpokenEdits.edit(take, before: before) else {
            return before + TextInsertion.text(take, before: before)
        }
        #expect(before.hasSuffix(edit.removed))
        return before.dropLast(edit.removed.count) + edit.inserted
    }

    @Test(arguments: [
        ("Umówmy się na dziewiątą. A nie, jednak na dziesiątą.", "Umówmy się na dziesiątą."),
        ("Umówmy się na dziewiątą, a nie, jednak na dziesiątą.", "Umówmy się na dziesiątą."),
        ("Umówmy się na dziewiątą a nie jednak na dziesiątą", "Umówmy się na dziesiątą"),
        ("Umówmy się na 9:00. A nie, jednak na 10:30.", "Umówmy się na 10:30."),
        ("Umówmy się na dziewiątą w kawiarni. Nie, jednak na dziesiątą, bo mam spotkanie.", "Umówmy się na dziesiątą w kawiarni, bo mam spotkanie."),
        ("Spotkajmy się w piątek o piątej. A nie, jednak w sobotę o szóstej. Pa!", "Spotkajmy się w sobotę o szóstej. Pa!"),
        ("Spotkajmy się w piątek. Nie, jednak we wtorek.", "Spotkajmy się we wtorek."),
        ("Spotkajmy się w piątek. A nie, jednak jutro.", "Spotkajmy się jutro."),
        ("Spotkajmy się w piątek. Jednak w sobotę o ósmej.", "Spotkajmy się w sobotę o ósmej."),
        ("Widzimy się o piątej? Nie, jednak o szóstej.", "Widzimy się o szóstej?"),
        ("Idę z Anią do kina. A nie, jednak z Tomkiem.", "Idę z Tomkiem do kina."),
        ("Będzie pięć osób na kolacji. Pomyłka, sześć osób.", "Będzie sześć osób na kolacji."),
        ("Let's meet on Friday at nine. No, wait, at ten.", "Let's meet on Friday at ten."),
        ("Let's meet on Friday. Sorry, I mean on Monday.", "Let's meet on Monday."),
        ("O dziewiątej mam czas. A nie, jednak o dziesiątej.", "O dziesiątej mam czas."),
    ])
    func replacesWhatWasMeant(take: String, expected: String) {
        #expect(result(take) == expected)
    }

    @Test func reachesTheTextAlreadyInTheField() {
        #expect(result("A nie, jednak na dziesiątą.", before: "Cześć! Umówmy się na dziewiątą.") == "Cześć! Umówmy się na dziesiątą.")
        #expect(result("A nie, jednak na dziesiątą.", before: "Umówmy się na dziewiątą. ") == "Umówmy się na dziesiątą.")
        #expect(result("Pomyliłem się, zmień poprzednie zdanie na: Zadzwonię jutro.", before: "Hej. Przyjadę dziś.") == "Hej. Zadzwonię jutro.")
    }

    @Test(arguments: [
        ("Hej. Przyjadę dziś. Pomyliłem się. Zmień poprzednie zdanie na zadzwonię jutro.", "Hej. Zadzwonię jutro."),
        ("Hej. Przyjadę dziś. Zmień poprzednie zdanie na. Zadzwonię jutro. Pasuje?", "Hej. Zadzwonię jutro. Pasuje?"),
        ("Hej. Przyjadę dziś. Usuń ostatnie zdanie.", "Hej. "),
        ("Hej. I'm coming today. Change the last sentence to I'll call you tomorrow.", "Hej. I'll call you tomorrow."),
        ("Kup mleko i chleb. Zamień mleko na masło.", "Kup masło i chleb."),
    ])
    func followsCommands(take: String, expected: String) {
        #expect(result(take) == expected)
    }

    @Test(arguments: [
        "Umówmy się na dziewiątą.", "Nie, jednak nie przyjdę.", "Dziękuję za pomoc. Przepraszam za spóźnienie.",
        "Umówmy się na dziewiątą. Jednak o dziesiątej mam spotkanie.", "Umówmy się na dziewiątą. Nie, jednak na dziesiątą nie zdążę.",
        "Chcę kawę, a nie herbatę.", "Zmień kolor na niebieski.", "To jest ładne. Zamień czerwony na niebieski.",
        "To nie jest jednak takie proste.", "No, actually I like it.", "Sorry, I am late.", "A nie, jednak na dziesiątą.",
        "Kupiłem to za sto złotych. Przepraszam, nie mam reszty.", "Actually, I agree. We should go.", "Wróć do domu na obiad.",
        "Pracuję w domu. Pomyliłem się w obliczeniach.",
    ])
    func leavesOrdinarySpeechAlone(take: String) {
        #expect(result(take) == take)
        #expect(result(take, before: "Cześć.") == "Cześć. " + take)
    }
}
