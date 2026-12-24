import Testing
@testable import CaptyloMobile

struct AcronymsTests {
    @Test(arguments: [
        ("Rozmawiałem z cso.", "Rozmawiałem z CSO."),
        ("Rozmawiałem z cs o o projekcie.", "Rozmawiałem z CSO o projekcie."),
        ("Potrzebny jest CS-o w firmie.", "Potrzebny jest CSO w firmie."),
        ("Cso. Cfo.", "CSO. CFO."),
        ("C M O.", "CMO."),
        ("Pracuje w H. R. w firmie.", "Pracuje w HR w firmie."),
        ("Pracuje w H. R.", "Pracuje w HR."),
        ("Wyślij pdf do hr, potem na B2b.", "Wyślij PDF do HR, potem na B2B."),
        ("Projektant u X w saas.", "Projektant UX w SaaS."),
        ("Faktura vat-u nie ma.", "Faktura VAT-u nie ma."),
        ("Kod X Y Z jest dobry.", "Kod XYZ jest dobry."),
    ])
    func writesAcronyms(heard: String, expected: String) {
        #expect(Acronyms().apply(heard) == expected)
    }

    @Test(arguments: [
        "A i tak pójdę na to spotkanie.", "Weź se o tym poczytaj.", "To jest pit, a i o tym wiem.", "Mam plik cs. O tym później.",
        "Is it us a lot?", "Co o tym myślisz?", "Kupiłem ram i ide do domu.", "J. R. R. Tolkien.", "Plan A i B.", "CSO i CEO.",
    ])
    func leavesOrdinaryWords(text: String) {
        #expect(Acronyms().apply(text) == text)
    }

    @Test func takesTheUsersOwn() {
        #expect(Acronyms(own: ["BDW", "bespokesoft"]).apply("Numer bdw i B d w w bespokesoft.") == "Numer BDW i BDW w bespokesoft.")
        #expect(Acronyms().apply("Numer bdw.") == "Numer bdw.")
    }
}
