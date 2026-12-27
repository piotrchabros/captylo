import Foundation
import Testing
@testable import CaptyloMobile

@MainActor
struct DictionaryTeachingTests {
    private static let words: Set<String> = ["firma", "nazywa", "się", "z", "to", "dobra", "jutro", "w", "piątek", "piątku", "kod", "kot", "może", "morze", "bez", "pok", "wyślij", "spotkanie", "do", "cloud", "claude", "code"]

    private func fixes(_ delivered: String, _ visible: String) -> [String] {
        DictionaryTeaching.fixes(delivered: delivered, visible: visible) { Self.words.contains(TokenDiff.key($0)) }
            .map { "\($0.misheard) -> \($0.correct)" }
    }

    private func makeStore() -> DictionaryStore {
        DictionaryStore(fileURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/dictionary.json"), paragraphs: false)
    }

    @Test func noticesAFixedName() {
        #expect(fixes("Firma nazywa się Bispoksoft.", "Firma nazywa się bespokesoft.") == ["Bispoksoft -> bespokesoft"])
        #expect(fixes("Bispoksoft to dobra firma.", "bespokesoft to dobra firma.") == ["Bispoksoft -> bespokesoft"])
        #expect(fixes("Bispok Soft to firma.", "bespokesoft to firma.") == ["Bispok Soft -> bespokesoft"])
        #expect(fixes("To bez pok soft.", "To bespokesoft.") == ["bez pok soft -> bespokesoft"])
        #expect(fixes("Wyślij to do supabase jutro.", "Wyślij to do Supabase jutro.") == ["supabase -> Supabase"])
    }

    @Test func findsTheTakeAmongOtherText() {
        #expect(fixes("Bispoksoft.", "Wyślij to jutro do bespokesoft.") == ["Bispoksoft -> bespokesoft"])
        #expect(fixes("Bispoksoft to firma.", "Spotkanie jutro. bespokesoft to firma. Wyślij kod w piątek.") == ["Bispoksoft -> bespokesoft"])
        // The field shows only the end of the take.
        #expect(fixes("Wyślij to jutro. Firma nazywa się Bispoksoft.", "Firma nazywa się bespokesoft.") == ["Bispoksoft -> bespokesoft"])
    }

    @Test func leavesOtherEditsAlone() {
        #expect(fixes("To dobra firma.", "To dobra firma.").isEmpty)
        #expect(fixes("To dobra firma.", "To dobra firma. Wyślij kod.").isEmpty)
        #expect(fixes("Spotkanie w piątek.", "Spotkanie w piątku.").isEmpty)
        #expect(fixes("To może jutro.", "To morze jutro.").isEmpty)
        #expect(fixes("To kod.", "To kot.").isEmpty)
        #expect(fixes("Spotkanie z Anią jutro.", "Spotkanie z Tomkiem jutro.").isEmpty)
        #expect(fixes("Wyślij Figmę jutro.", "Wyślij Figma jutro.").isEmpty)
        #expect(fixes("Spotkanie 10.", "Spotkanie 11.").isEmpty)
    }

    private func fix(_ before: String, _ selected: String, _ after: String, _ visible: String) -> String? {
        DictionaryTeaching.Selection(selected, before: before, after: after)
            .flatMap { DictionaryTeaching.fix(of: $0, visible: visible) { Self.words.contains(TokenDiff.key($0)) } }
            .map { "\($0.misheard) -> \($0.correct)" }
    }

    @Test func noticesSelectedWordsWrittenAnew() {
        #expect(fix("Wyślij to do ", "Cloud Code", " jutro.", "Wyślij to do Claude Code jutro.") == "Cloud Code -> Claude Code")
        // Dictated: a take ends with a period.
        #expect(fix("Wyślij to do ", "Cloud Code", " jutro.", "Wyślij to do Claude Code. jutro.") == "Cloud Code -> Claude Code")
        #expect(fix("", "Kap tylo", " to firma", "Captylo to firma") == "Kap tylo -> Captylo")
        // The user went on writing.
        #expect(fix("To ", "cloud code", "", "To Claude Code i dobra firma") == "cloud code -> Claude Code")
        // The words around the place come up twice.
        #expect(fix("to ", "Cloud Code", " to kod", "to Claude Code to kod") == "Cloud Code -> Claude Code")
        // Words selected in part count whole.
        #expect(fix("To Cl", "oud Co", "de jutro", "To Claude Code jutro") == "Cloud Code -> Claude Code")
        #expect(fix("Firma ", "Bispoksoft", ".", "Firma bespokesoft.") == "Bispoksoft -> bespokesoft")
        #expect(fix("", "Firma nazywa się Bispoksoft", " jutro", "Firma nazywa się bespokesoft jutro") == "Bispoksoft -> bespokesoft")
    }

    @Test func leavesOtherSelectionsAlone() {
        #expect(fix("To ", "Cloud Code", " jutro", "To Cloud Code jutro") == nil)
        #expect(fix("To ", "Cloud Code", " jutro", "To jutro") == nil)
        #expect(fix("To ", "Cloud Code", " jutro", "To dobra firma jutro") == nil)
        #expect(fix("Spotkanie ", "w piątek", " z firmą", "Spotkanie w piątku z firmą") == nil)
        #expect(fix("To ", "może", " jutro", "To morze jutro") == nil)
        #expect(fix("", "dobra firma", " to kod", "Dobra firma to kod") == nil)
        #expect(fix("To ", "Cloud Code", " jutro", "Inny tekst") == nil)
        #expect(fix("To ", " ", "jutro", "To jutro") == nil)
    }

    @Test func teachesOneRulePerSpelling() {
        let store = makeStore()
        #expect(store.teach(TermCorrection(misheard: "Bispoksoft", correct: "bespokesoft")) == nil)
        #expect(store.teach(TermCorrection(misheard: "bispok soft", correct: "bespokesoft")) == nil)
        #expect(store.data.replacements.map(\.triggers) == [["Bispoksoft", "bispok soft"]])
        let text = TextProcessor.applyReplacements("Firma bispoksoft, czyli Bispok Soft.", rules: store.data.replacements)
        #expect(text == "Firma bespokesoft, czyli bespokesoft.")
        // The newest lesson wins.
        #expect(store.teach(TermCorrection(misheard: "bispoksoft", correct: "BespokeSoft")) == nil)
        #expect(store.data.replacements.map(\.triggers) == [["bispok soft"], ["bispoksoft"]])
    }

    @Test func readsDictatedForms() {
        #expect(DictionaryTeaching.heardForms("Bispoksoft. Bispok soft. ") == ["Bispoksoft", "Bispok soft"])
        #expect(DictionaryTeaching.heardForms("kap tylo, kaptilo,") == ["kap tylo", "kaptilo"])
        #expect(DictionaryTeaching.heardForms("node.js") == ["node.js"])
    }
}
