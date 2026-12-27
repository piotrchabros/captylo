import AppKit
import Foundation
import Testing
@testable import Captylo

@MainActor
struct NoteShortcutsTests {
    private final class Output: TextDelivering {
        var delivered: [(text: String, settings: OutputSettings)] = []
        var result = OutputResult.pasted

        func deliver(_ text: String, _ settings: OutputSettings) async -> OutputResult {
            delivered.append((text, settings))
            return result
        }

        func copy(_ text: String) {}
    }

    private static let one: UInt16 = 0x12
    private static let combo = Hotkey(kind: .key, keyCode: one, flags: [.control, .option])

    private let database: Database
    private let output = Output()
    private let shortcuts: NoteShortcuts

    /// Never started: nothing is registered with the system.
    init() throws {
        database = Database(modelContainer: try Store.makeInMemoryContainer())
        shortcuts = NoteShortcuts(
            database: database,
            output: output,
            toasts: FakeToasts(),
            outputSettings: { OutputSettings(trailingSpace: true) },
            dictationHotkey: { .rightOption }
        )
    }

    private func error(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags, dictation: Hotkey = .rightOption) -> String? {
        NoteShortcuts.validate(Hotkey(kind: .key, keyCode: keyCode, flags: flags), dictationHotkey: dictation)
    }

    @Test func acceptsCombosThatDoNotType() {
        #expect(error(Self.one, [.control, .option]) == nil)
        #expect(error(Self.one, [.control, .shift, .command]) == nil)
        #expect(error(KeyCode.f13, []) == nil)
    }

    @Test func rejectsCombosThatTypeOrBelongToSomethingElse() {
        // ⌥A is "ą" on the Polish layout.
        #expect(error(KeyCode.a, [.option]) != nil)
        #expect(error(KeyCode.a, [.option, .shift]) != nil)
        #expect(error(Self.one, [.function, .control]) != nil)
        #expect(error(KeyCode.v, [.command]) != nil)
        #expect(error(KeyCode.n, [.control, .option, .command]) != nil)
        #expect(error(Self.one, [.control, .option], dictation: Self.combo) != nil)
        #expect(NoteShortcuts.validate(.rightCommand, dictationHotkey: .rightOption) != nil)
    }

    @Test func carbonComboCarriesTheModifiers() {
        let hotkey = Hotkey(kind: .key, keyCode: KeyCode.m, flags: [.control, .option, .command])
        #expect(GlobalShortcut.Combo(hotkey) == GlobalShortcut.meeting)
    }

    @Test func assignsOneComboToOneNoteAndRemovesIt() async throws {
        let first = NoteRecord(title: "Podpis", body: "Pozdrawiam")
        let second = NoteRecord(title: "Adres", body: "Prosta 1")
        try await database.createNote(first)
        try await database.createNote(second)

        #expect(await shortcuts.assign(Self.combo, to: first.id) == nil)
        #expect(try await database.note(id: first.id)?.shortcut == Self.combo)
        #expect(await shortcuts.assign(Self.combo, to: second.id)?.contains("Podpis") == true)
        #expect(try await database.note(id: second.id)?.shortcut == nil)
        #expect(await shortcuts.assign(Self.combo, to: first.id) == nil)

        #expect(await shortcuts.remove(from: first.id) == nil)
        #expect(try await database.notesWithShortcut().isEmpty)
        #expect(await shortcuts.assign(Self.combo, to: second.id) == nil)
    }

    @Test func pastesTheCurrentTextWithoutATrailingSpace() async throws {
        let note = NoteRecord(body: "stara")
        try await database.createNote(note)
        try await database.modifyNote(id: note.id) { $0.body = "nowa" }
        await shortcuts.paste(noteID: note.id)
        #expect(output.delivered.map(\.text) == ["nowa"])
        #expect(output.delivered.first?.settings.trailingSpace == false)
    }

    @Test func pastesNothingForAnEmptyNoteOrDuringATake() async throws {
        let empty = NoteRecord(title: "Pusta", body: " \n")
        let full = NoteRecord(body: "tekst")
        try await database.createNote(empty)
        try await database.createNote(full)
        await shortcuts.paste(noteID: empty.id)
        shortcuts.isDictating = { true }
        await shortcuts.paste(noteID: full.id)
        #expect(output.delivered.isEmpty)
    }
}
