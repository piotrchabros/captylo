import Foundation
import Testing
@testable import CaptyloMobile

struct TextStyleTests {
    @Test func plainNeedsNoModel() {
        #expect(TextStyle.plain.instructions(for: "Cześć") == nil)
    }

    @Test func namesTheLanguageOfTheText() throws {
        let polish = try #require(TextStyle.formal.instructions(for: "Możesz mi podesłać tę umowę?"))
        #expect(polish.contains("Write in Polish"))
        let english = try #require(TextStyle.casual.instructions(for: "Could you send me the report by Friday?"))
        #expect(english.contains("Write in English"))
    }

    @Test func trimsTheAnswer() {
        #expect(TextStyle.accepted("  „Proszę o umowę.”\n", for: "daj umowę") == "Proszę o umowę.")
        #expect(TextStyle.accepted("\"Tak\" i \"nie\"", for: "\"tak\" i \"nie\"") == "\"Tak\" i \"nie\"")
    }

    @Test func refusesAnswersThatAreNotTheText() {
        #expect(TextStyle.accepted("  ", for: "Będę o 18") == nil)
        #expect(TextStyle.accepted(String(repeating: "bardzo ", count: 60), for: "Będę później") == nil)
        #expect(TextStyle.accepted("Ok", for: String(repeating: "długi tekst ", count: 10)) == nil)
    }

    @Test func keepsTheNumbers() {
        #expect(TextStyle.accepted("Będę o 19.", for: "będę o 18") == nil)
        #expect(TextStyle.accepted("Faktura na 1250 zł.", for: "faktura 1250 zł") != nil)
    }

    @Test func theChosenStyleIsKept() {
        let store = SharedStore(defaults: UserDefaults(suiteName: "captylo.tests.\(UUID().uuidString)")!)
        #expect(store.textStyle == .plain)
        store.textStyle = .formal
        #expect(store.textStyle == .formal)
    }
}
