import Foundation

/// Per-note global shortcuts: the combo saved on a note (`NoteRecord.shortcut`) pastes its text
/// into the active field of any app. Keeps one Carbon `GlobalShortcut` registered per note that
/// has a combo, in step with the store (`refresh`). Registers nothing until `start()`, so the
/// design preview and the test host never take a combo from the running app.
@MainActor
final class NoteShortcuts {
    private let database: Database
    private let output: any TextDelivering
    private let toasts: any ToastPresenting
    private let outputSettings: () -> OutputSettings
    private let dictationHotkey: () -> Hotkey
    private let openAccessibilitySettings: () -> Void
    private let didChange: () -> Void

    /// A take records, transcribes or pastes: its Cmd+V must not meet ours. Set by `AppState`.
    var isDictating: () -> Bool = { false }
    /// Right before our Cmd+V: self-learning stops watching the field, so a pasted note is never
    /// read as the user's correction of the last dictation. Set by `AppState`.
    var willPaste: () -> Void = {}
    /// Pauses every other Captylo shortcut while a combo is captured. Set by `AppState`.
    var setOthersPaused: (Bool) -> Void = { _ in }

    private var isActive = false
    private var isPaused = false
    private var isPasting = false
    private var wanted: [UUID: Hotkey] = [:]
    private var registered: [UUID: GlobalShortcut] = [:]
    /// The newest `refresh` wins when two overlap.
    private var generation = 0

    init(
        database: Database,
        output: any TextDelivering,
        toasts: any ToastPresenting,
        outputSettings: @escaping () -> OutputSettings,
        dictationHotkey: @escaping () -> Hotkey,
        openAccessibilitySettings: @escaping () -> Void = {},
        didChange: @escaping () -> Void = {}
    ) {
        self.database = database
        self.output = output
        self.toasts = toasts
        self.outputSettings = outputSettings
        self.dictationHotkey = dictationHotkey
        self.openAccessibilitySettings = openAccessibilitySettings
        self.didChange = didChange
    }

    // MARK: Registration

    func start() {
        isActive = true
        Task { await refresh() }
    }

    func stop() {
        isActive = false
        rearm()
    }

    /// Reads the combos from the store and registers exactly those (a change, a deleted note).
    func refresh() async {
        guard isActive else { return }
        generation += 1
        let current = generation
        do {
            let notes = try await database.notesWithShortcut()
            guard current == generation else { return }
            wanted = Dictionary(notes.compactMap { note in note.shortcut.map { (note.id, $0) } }, uniquingKeysWith: { first, _ in first })
            rearm()
        } catch {
            Log.data.error("Reading the note shortcuts failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// While the note captures a combo every Captylo shortcut is off: a registered one would run
    /// instead of reaching the capture.
    func setPaused(_ paused: Bool) {
        isPaused = paused
        setOthersPaused(paused)
        rearm()
    }

    private func rearm() {
        let target = isActive && !isPaused ? wanted : [:]
        // Dropped ones first: a combo may have moved from one note to another.
        for (id, shortcut) in registered where target[id].map(GlobalShortcut.Combo.init) != shortcut.combo {
            shortcut.unregister()
            registered[id] = nil
        }
        for (id, hotkey) in target where registered[id] == nil {
            let shortcut = GlobalShortcut(GlobalShortcut.Combo(hotkey)) { [weak self] in
                guard let self else { return }
                Task { await self.paste(noteID: id) }
            }
            if shortcut.register() {
                registered[id] = shortcut
            }
        }
    }

    // MARK: Assigning

    /// Saves `hotkey` on the note. Nil on success, else the Polish message (nothing changed).
    /// Call while paused, so the check whether another app holds the combo is not our own.
    func assign(_ hotkey: Hotkey, to noteID: UUID) async -> String? {
        if let error = Self.validate(hotkey, dictationHotkey: dictationHotkey()) { return error }
        do {
            let owner = try await database.notesWithShortcut().first { $0.shortcut == hotkey && $0.id != noteID }
            if let owner {
                return String(localized: "Ten skrót ma już notatka „\(owner.displayTitle)”.")
            }
        } catch {
            return Self.message(error)
        }
        if isActive {
            let probe = GlobalShortcut(GlobalShortcut.Combo(hotkey)) {}
            guard probe.register() else {
                return String(localized: "Tego skrótu używa już inna aplikacja. Wybierz inny.")
            }
            probe.unregister()
        }
        return await save(hotkey, on: noteID)
    }

    func remove(from noteID: UUID) async -> String? {
        await save(nil, on: noteID)
    }

    private func save(_ hotkey: Hotkey?, on noteID: UUID) async -> String? {
        do {
            guard try await database.modifyNote(id: noteID, { $0.shortcut = hotkey }) != nil else {
                return Self.message(DatabaseError.notFound(noteID))
            }
        } catch {
            Log.data.error("Saving a note shortcut failed: \(error.localizedDescription, privacy: .public)")
            return Self.message(error)
        }
        await refresh()
        didChange()
        return nil
    }

    private static func message(_ error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// Polish message, or nil when a note may use the combo. Stricter than `Hotkey.validate`:
    /// Carbon needs a plain key and knows no Fn, and ⌥ (or ⌥⇧) with a key types Polish letters.
    static func validate(_ hotkey: Hotkey, dictationHotkey: Hotkey) -> String? {
        let flags = hotkey.modifierFlags
        guard hotkey.kind == .key else {
            return String(localized: "Skrót notatki musi mieć też zwykły klawisz, np. ⌃⌥1.")
        }
        if let error = Hotkey.validate(hotkey) { return error }
        if flags.contains(.function) {
            return String(localized: "Skrót notatki nie może używać klawisza Fn.")
        }
        if !KeyCode.isFunctionKey(hotkey.keyCode), flags.isDisjoint(with: [.control, .command]) {
            return String(localized: "Dodaj ⌃ albo ⌘. Sam ⌥ z klawiszem wpisuje znaki, np. ą i ę.")
        }
        let combo = GlobalShortcut.Combo(hotkey)
        let own = [GlobalShortcut.meeting, GlobalShortcut.correction, GlobalShortcut.note]
        if hotkey == dictationHotkey || own.contains(where: { $0.keyCode == combo.keyCode && $0.modifiers == combo.modifiers }) {
            return String(localized: "Tego skrótu używa już Captylo. Wybierz inny.")
        }
        return nil
    }

    // MARK: Pasting

    /// The note's current text at the cursor, like a dictation (the clipboard is restored), but
    /// without the trailing space.
    func paste(noteID: UUID) async {
        guard !isPasting else { return }
        guard !isDictating() else {
            toasts.showInfo(String(localized: "Najpierw zakończ dyktowanie, potem wklej notatkę."))
            return
        }
        isPasting = true
        defer { isPasting = false }

        let note: NoteRecord?
        do {
            note = try await database.note(id: noteID)
        } catch {
            toasts.showError(Self.message(error))
            return
        }
        guard let note else {
            await refresh()
            return
        }
        guard !note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            toasts.showInfo(String(localized: "Ta notatka jest pusta: \(note.displayTitle)"))
            return
        }
        willPaste()
        var settings = outputSettings()
        settings.trailingSpace = false
        if case .copiedOnly = await output.deliver(note.body, settings) {
            let open = openAccessibilitySettings
            toasts.showAction(
                message: String(localized: "Skopiowano - naciśnij ⌘V"),
                buttonTitle: String(localized: "Włącz dostęp"),
                action: { open() }
            )
        }
    }
}
