import Foundation
import Observation

/// The keyboard's state: typing (`TypingState`, `Autocorrect`) and dictation. It never records
/// and never talks to the network: it sends commands to the app (`SessionCommand`), reads
/// `KeyboardState` from the App Group and inserts each finished take once
/// (`SharedStore.consumedTakeID`).
@MainActor
@Observable
final class KeyboardModel {
    enum Display: Equatable {
        /// "Pełny dostęp" is off: no App Group, so no session.
        case needsFullAccess
        /// No session runs; the mic opens the app.
        case needsSession
        case ready
        case listening(since: Date)
        case transcribing
        /// An error or a hint, until the next tap.
        case message(String)
    }

    private(set) var display: Display = .needsSession
    private(set) var typing = TypingState()
    /// The words offered in the bar, best first.
    private(set) var suggestions: [String] = []
    /// The one of them that the next space or mark puts in by itself.
    private(set) var correction: String?
    /// A dictated word the user fixed by hand, to be kept in the dictionary if they tap it.
    private(set) var offer: TermCorrection?
    var showsGlobe = true

    @ObservationIgnored var actions: KeyboardActions?
    @ObservationIgnored private let store: SharedStore
    @ObservationIgnored private let autocorrect: Autocorrect?
    @ObservationIgnored private var isAutocorrectOn = true
    /// Words the user kept after a correction, and names from the contacts.
    @ObservationIgnored private var learned: Set<String>
    @ObservationIgnored private var names: Set<String> = []
    @ObservationIgnored private let dictionaryURL: URL
    /// The correct words of the dictionary: never misheard, and not typing mistakes.
    @ObservationIgnored private var dictionaryWords: Set<String> = []
    /// The last takes as they were inserted, newest first, to notice words fixed by hand.
    @ObservationIgnored private var takes: [String] = []
    @ObservationIgnored private var declined: Set<TermCorrection> = []
    @ObservationIgnored private var offerTask: Task<Void, Never>?
    /// A spoken correction, until the next key: delete brings back the words as they were said.
    @ObservationIgnored private var spokenUndo: (inserted: String, original: String)?
    /// The last correction, while a delete right after it can still take it back.
    @ObservationIgnored private var undo: (typed: String, inserted: String)?
    /// The letters typed since the last space: the field's text must end with them before a
    /// correction may replace anything.
    @ObservationIgnored private var run = ""
    /// A tapped suggestion added the space before the cursor; a mark typed next takes its place.
    @ObservationIgnored private var endsWithOwnSpace = false
    @ObservationIgnored private var notifier: DarwinNotifier?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var deleteTask: Task<Void, Never>?

    /// The marks that end a word for good. Not "@", "/", digits or a hyphen: those build addresses,
    /// codes and compounds.
    private static let endingMarks: Set<Character> = Set(".,?!:;…)\"”")
    /// How words begin; read once in the background, since it takes the whole word list.
    @ObservationIgnored private var wordStart: (polish: [Double], english: [Double])?
    private static let learnedKey = "autocorrect.learned"
    private static let learnedLimit = 1_000

    init(store: SharedStore, dictionaryURL: URL = SharedSession.dictionaryURL) {
        self.store = store
        self.dictionaryURL = dictionaryURL
        autocorrect = Bundle.main.url(forResource: "lexicon", withExtension: "bin")
            .flatMap(Lexicon.init(url:)).map(Autocorrect.init(lexicon:))
        learned = Set(UserDefaults.standard.stringArray(forKey: Self.learnedKey) ?? [])
        if let lexicon = autocorrect?.lexicon {
            Task { [weak self] in
                let start = await Task.detached(priority: .utility) { lexicon.nextLetters([]) }.value
                self?.wordStart = start
            }
        }
    }

    func appear(startsWithNumbers: Bool) {
        typing = TypingState()
        typing.page = startsWithNumbers ? .numbers : .letters
        syncShift()
        isAutocorrectOn = store.isAutocorrectOn
        run = ""
        undo = nil
        takes = []
        offer = nil
        if actions?.hasFullAccess() ?? false {
            readDictionary()
        }
        suggest()
        notifier = DarwinNotifier(names: [SharedSession.stateChanged]) { [weak self] _ in
            self?.syncState()
        }
        syncState()
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.refreshAlive()
            }
        }
    }

    func disappear() {
        notifier = nil
        pollTask?.cancel()
        pollTask = nil
        offerTask?.cancel()
        stopDeleting()
    }

    // MARK: Taps

    func micTapped() {
        guard let actions else { return }
        guard actions.hasFullAccess() else {
            display = .needsFullAccess
            return
        }
        switch display {
        case .listening:
            DarwinNotifier.post(SessionCommand.stop.notificationName)
            display = .transcribing
        case .transcribing:
            return
        default:
            if store.isSessionAlive() {
                DarwinNotifier.post(SessionCommand.start.notificationName)
                display = .listening(since: .now)
            } else if !actions.openApp() {
                display = .message(String(localized: "Otwórz aplikację Captylo i włącz dyktowanie."))
            }
        }
    }

    func cancelTapped() {
        DarwinNotifier.post(SessionCommand.cancel.notificationName)
        display = store.isSessionAlive() ? .ready : .needsSession
    }

    // MARK: Typing

    func handle(_ event: KeyEvent) {
        guard let actions else { return }
        offer = nil
        defer { watchTakes() }
        if case .space = event {
            endsWithOwnSpace = false
            spokenUndo = nil
            correctWord(before: " ")
            if typing.spaceTapped(before: actions.textBefore()) {
                actions.deleteBackward()
                enter(". ")
            } else {
                enter(" ")
            }
            run = ""
            suggest()
            return
        }
        if case .deleteDown = event {} else { spokenUndo = nil }
        typing.otherKeyTapped()
        switch event {
        case .insert(let text):
            type(typing.cased(text))
        case .emoji(let emoji):
            run = ""
            undo = nil
            enter(emoji)
        case .newline:
            typing.page = .letters
            correctWord(before: "\n")
            enter("\n")
            run = ""
        case .shift:
            typing.shiftTapped()
        case .page(let page):
            typing.page = page
        case .globe:
            actions.nextKeyboard()
        case .deleteDown:
            startDeleting()
        case .deleteUp:
            stopDeleting()
        case .space:
            break
        }
        suggest()
    }

    /// A letter grows the word, anything else ends it and may correct it.
    private func type(_ text: String) {
        if text.allSatisfy({ Autocorrect.isLetter($0) || Autocorrect.isApostrophe($0) }) {
            undo = nil
            run += text
        } else {
            undo = nil
            if text.allSatisfy(Self.endingMarks.contains) {
                if endsWithOwnSpace, actions?.textBefore()?.last == " " {
                    actions?.deleteBackward()
                }
                correctWord(before: text)
            }
            run = ""
        }
        endsWithOwnSpace = false
        enter(text)
    }

    // MARK: Autocorrect

    /// The words autocorrect leaves alone.
    private var kept: Set<String> {
        learned.union(names).union(dictionaryWords)
    }

    /// The names in the user's contacts are not mistakes.
    func addNames(_ names: [String]) {
        self.names = Set(names.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
    }

    /// Puts the suggestion in place of the word being typed, with a space.
    func suggestionTapped(_ suggestion: String) {
        guard let typed = wordAtCursor() else { return }
        if suggestion == typed.word {
            learn(suggestion)
        }
        replace(typed.word, with: suggestion)
        enter(" ")
        endsWithOwnSpace = true
        run = ""
        undo = nil
        suggest()
        watchTakes()
    }

    /// The word before the cursor, unless the cursor stands inside a word or the field says no.
    private func wordAtCursor() -> Autocorrect.Typed? {
        guard isAutocorrectOn, let actions, actions.allowsCorrection() else { return nil }
        if let next = actions.textAfter()?.first, Autocorrect.isLetter(next) { return nil }
        return Autocorrect.typed(before: actions.textBefore())
    }

    /// Which letters likely come next, so their keys catch taps beside them. Off together with
    /// autocorrect.
    func nextLetters() -> [String: Double]? {
        guard isAutocorrectOn, let autocorrect, let actions, actions.allowsCorrection() else { return nil }
        if let next = actions.textAfter()?.first, Autocorrect.isLetter(next) { return nil }
        let before = actions.textBefore() ?? ""
        if let typed = Autocorrect.typed(before: before) {
            return autocorrect.nextLetters(after: typed.word, context: typed.context)
        }
        // A new word, but not inside an address or a number.
        guard before.last.map({ $0.isWhitespace || "\"„“«([".contains($0) }) ?? true else { return nil }
        let context = before.suffix(120).split { !Autocorrect.isLetter($0) }.suffix(5).map(String.init)
        return autocorrect.nextLetters(after: "", context: context, start: wordStart)
    }

    private func suggest() {
        guard let autocorrect, let typed = wordAtCursor() else {
            suggestions = []
            correction = nil
            return
        }
        let guess = autocorrect.guess(typed, learned: kept)
        correction = wasTyped(typed) ? guess.correction : nil
        // With a correction the typed word comes first, so one tap keeps it.
        suggestions = correction == nil ? guess.suggestions : Array(([typed.word] + guess.suggestions).prefix(3))
    }

    /// The word ends with what was just typed here. False for a word the cursor was only moved
    /// to, and when the field reports its text late.
    private func wasTyped(_ typed: Autocorrect.Typed) -> Bool {
        !run.isEmpty && (typed.word.hasSuffix(run) || run.hasSuffix(typed.word))
    }

    private func correctWord(before mark: String) {
        undo = nil
        guard let autocorrect, let typed = wordAtCursor(), wasTyped(typed),
              let fixed = autocorrect.guess(typed, learned: kept).correction else { return }
        replace(typed.word, with: fixed)
        undo = (typed.word, fixed + mark)
    }

    private func replace(_ word: String, with text: String) {
        guard let actions else { return }
        for _ in word {
            actions.deleteBackward()
        }
        actions.insert(text)
    }

    /// A dictated text, or the change it asks for (`SpokenEdits`).
    private func insertTake(_ text: String) {
        let before = actions?.textBefore()
        let plain = TextInsertion.text(text, before: before)
        spokenUndo = nil
        guard store.areSpokenEditsOn, let edit = SpokenEdits.edit(text, before: before) else {
            enter(plain)
            takes = Array(([text] + takes).prefix(Self.watchedTakes))
            return
        }
        for _ in edit.removed {
            actions?.deleteBackward()
        }
        enter(edit.inserted)
        spokenUndo = (edit.inserted, edit.removed + plain)
        // What the user changed their mind about is not a misheard word.
        takes = [edit.inserted]
    }

    private func undoSpokenEdit() -> Bool {
        guard let undo = spokenUndo else { return false }
        spokenUndo = nil
        // The field may show only the end of a long text.
        guard !undo.inserted.isEmpty, let before = actions?.textBefore(), before.hasSuffix(undo.inserted) else { return false }
        replace(undo.inserted, with: undo.original)
        takes = []
        return true
    }

    /// Delete right after a correction brings back what was typed, and the word is kept from
    /// then on.
    private func undoCorrection() -> Bool {
        guard let undo else { return false }
        self.undo = nil
        guard let before = actions?.textBefore(), before.hasSuffix(undo.inserted) else { return false }
        replace(undo.inserted, with: undo.typed)
        learn(undo.typed)
        return true
    }

    private func learn(_ word: String) {
        guard learned.insert(word.lowercased()).inserted else { return }
        let list = (UserDefaults.standard.stringArray(forKey: Self.learnedKey) ?? []) + [word.lowercased()]
        UserDefaults.standard.set(Array(list.suffix(Self.learnedLimit)), forKey: Self.learnedKey)
    }

    // MARK: Teaching the dictionary

    private static let watchedTakes = 5

    private func readDictionary() {
        let data = DictionaryStore(fileURL: dictionaryURL, paragraphs: false).data
        let phrases = data.vocabulary + data.replacements.map(\.replacement)
        dictionaryWords = Set(phrases.flatMap { [$0.lowercased()] + TokenDiff.words($0).map(TokenDiff.key) })
    }

    /// Looks for a fixed word once the user stops typing.
    private func watchTakes() {
        offerTask?.cancel()
        guard !takes.isEmpty else { return }
        offerTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.findOffer()
        }
    }

    private func findOffer() {
        guard let actions, actions.hasFullAccess(), let autocorrect else { return }
        let visible = (actions.textBefore() ?? "") + (actions.textAfter() ?? "")
        // A message sent right after the fix empties the field: the offer stays.
        guard !visible.isEmpty else { return }
        offer = takes.lazy
            .flatMap { DictionaryTeaching.fixes(delivered: $0, visible: visible, isRealWord: autocorrect.knows) }
            .first { !declined.contains($0) && !dictionaryWords.contains($0.misheard.lowercased()) }
    }

    func offerAccepted() {
        guard let offer else { return }
        offerDeclined()
        let error = DictionaryStore(fileURL: dictionaryURL, paragraphs: false).teach(offer)
        readDictionary()
        suggestions = []
        correction = nil
        let message = Display.message(error ?? String(localized: "Zapamiętałem: \(offer.misheard) → \(offer.correct)"))
        display = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.display == message else { return }
            self.display = self.store.isSessionAlive() ? .ready : .needsSession
        }
    }

    /// The same pair is not offered again.
    func offerDeclined() {
        if let offer { declined.insert(offer) }
        offer = nil
    }

    /// The system says the text or the cursor changed.
    func textDidChange() {
        guard let actions else { return }
        typing.systemReportedChange(before: actions.textBefore(), capitalization: actions.capitalization())
        suggest()
        watchTakes()
    }

    private func enter(_ text: String) {
        actions?.insert(text)
        syncShift(inserted: text)
    }

    private func syncShift(inserted: String? = nil) {
        guard let actions else { return }
        typing.textChanged(before: actions.textBefore(), inserted: inserted, capitalization: actions.capitalization())
    }

    /// One delete at once, then repeats while held.
    private func startDeleting() {
        guard deleteTask == nil else { return }
        endsWithOwnSpace = false
        if undoSpokenEdit() || undoCorrection() {
            run = ""
        } else {
            actions?.deleteBackward()
            if !run.isEmpty { run.removeLast() }
        }
        syncShift()
        deleteTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                self?.actions?.deleteBackward()
                self?.run = ""
                self?.syncShift()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    private func stopDeleting() {
        deleteTask?.cancel()
        deleteTask = nil
    }

    // MARK: State

    private func syncState() {
        guard actions?.hasFullAccess() ?? false else {
            display = .needsFullAccess
            return
        }
        let state = store.readState()
        let alive = store.isSessionAlive()
        switch state.phase {
        case .listening:
            display = alive ? .listening(since: state.startedAt ?? .now) : .needsSession
        case .transcribing:
            display = alive ? .transcribing : .needsSession
        case .done, .failed:
            if state.takeID > store.consumedTakeID {
                store.consumedTakeID = state.takeID
                let fresh = state.finishedAt.map { Date.now.timeIntervalSince($0) <= SharedSession.resultFreshness } ?? false
                if fresh, state.phase == .done, let text = state.text {
                    insertTake(text)
                    run = ""
                    undo = nil
                    suggest()
                } else if fresh, state.phase == .failed, let message = state.errorMessage {
                    display = .message(message)
                    return
                }
            }
            if case .message = display { return }
            display = alive ? .ready : .needsSession
        case .idle:
            display = alive ? .ready : .needsSession
        }
    }

    /// The app may end the session (idle limit, a call) or be killed without a word.
    private func refreshAlive() {
        let alive = store.isSessionAlive()
        switch display {
        case .ready, .needsSession:
            display = alive ? .ready : .needsSession
        case .listening, .transcribing:
            if !alive {
                display = .needsSession
            }
        case .needsFullAccess, .message:
            break
        }
    }
}
