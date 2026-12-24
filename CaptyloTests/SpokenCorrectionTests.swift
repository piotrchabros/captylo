import Foundation
import Testing
@testable import Captylo

/// The Mac side of spoken corrections; the rules are tested in `CaptyloMobileTests/SpokenEditsTests`.
struct SpokenCorrectionTests {
    @Test func findsTheOldWordsRightBeforeTheCaret() throws {
        let field = "Hej 👋 Umówmy się na dziewiątą. Reszta"
        let caret = ("Hej 👋 Umówmy się na dziewiątą. " as NSString).length
        let before = try #require(FieldTextReplacer.context(in: field, caret: caret))
        let edit = try #require(SpokenEdits.edit("A nie, jednak na dziesiątą.", before: before))
        #expect(edit == SpokenEdits.Edit(removed: "dziewiątą. ", inserted: "dziesiątą."))
        let range = try #require(FieldTextReplacer.range(of: edit.removed, before: caret, in: field))
        #expect((field as NSString).replacingCharacters(in: range, with: edit.inserted + " ") == "Hej 👋 Umówmy się na dziesiątą. Reszta")
    }

    @Test func refusesAPlaceThatDoesNotMatch() {
        #expect(FieldTextReplacer.range(of: "abc", before: 3, in: "abd") == nil)
        #expect(FieldTextReplacer.range(of: "abc", before: 2, in: "abc") == nil)
        #expect(FieldTextReplacer.range(of: "", before: 0, in: "abc") == nil)
        #expect(FieldTextReplacer.context(in: "abc", caret: 9) == nil)
    }
}
