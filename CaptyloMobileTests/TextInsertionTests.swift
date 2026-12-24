import Testing
@testable import CaptyloMobile

struct TextInsertionTests {
    @Test func addsASpaceOnlyBetweenWords() {
        #expect(TextInsertion.text(" Cześć ", before: nil) == "Cześć")
        #expect(TextInsertion.text("Cześć", before: "") == "Cześć")
        #expect(TextInsertion.text("świecie", before: "Cześć") == " świecie")
        #expect(TextInsertion.text("świecie", before: "Cześć ") == "świecie")
        #expect(TextInsertion.text("świecie", before: "Cześć\n") == "świecie")
        #expect(TextInsertion.text("cytat", before: "„") == "cytat")
        #expect(TextInsertion.text(", dobrze", before: "Tak") == ", dobrze")
        #expect(TextInsertion.text("  ", before: "Tak") == "")
    }
}
