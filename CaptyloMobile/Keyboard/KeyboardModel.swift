import Foundation
import Observation

/// The keyboard's state: typing (`TypingState`, `Autocorrect`) and dictation. It never records:
/// it sends commands to the app (`SessionCommand`), reads `KeyboardState` from the App Group and
/// inserts each finished take once, if the user is in this keyboard (`SharedStore.consumeTake`).
/// It talks to the network only to change a text's style (`TextRewriter`).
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
        /// The tone of a take or of the selected text is being changed (`TextRewriter`).
        case rewriting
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
    /// The tone of every take.
    private(set) var style = TextStyle.plain
    /// The bar shows the styles to pick from.
    private(set) var isChoosingStyle = false
    /// The selected text, which a style in the bar rewrites.
    private(set) var selection: String?
    /// The user saved an AI key; without one a style only says where to add it.
    private(set) var canStyle = false
    var showsGlobe = true

    @ObservationIgnored var actions: KeyboardActions?
    @ObservationIgnored private let store: SharedStore
    /// This keyboard among those iOS keeps alive (`SharedStore.activeKeyboard`).
    @ObservationIgnored private let id = UUID().uuidString
    @ObservationIgnored private let autocorrect: Autocorrect?
    @ObservationIgnored private var isAutocorrectOn = true
    /// Words the user kept after a correction, and names from the contacts.
    @ObservationIgnored private var learned: Set<String>
    @ObservationIgnored private var names: Set<String> = []
    /// The words typed most, counted here.
    @ObservationIgnored private var habits: WordHabits
    @ObservationIgnored private var areHabitsOn = true
    @ObservationIgnored private var unsavedHabits = 0
    @ObservationIgnored private let dictionaryURL: URL
    /// The correct words of the dictionary: never misheard, and not typing mistakes.
    @ObservationIgnored private var dictionaryWords: Set<String> = []
    /// The last takes as they were inserted, newest first, to notice words fixed by hand.
    @ObservationIgnored private var takes: [String] = []
    /// The words selected last, to notice when they are written or dictated anew.
    @ObservationIgnored private var selectedWords: DictionaryTeaching.Selection?
    @ObservationIgnored private var declined: Set<TermCorrection> = []
    @ObservationIgnored private var offerTask: Task<Void, Never>?
    @ObservationIgnored private var rewriteTask: Task<Void, Never>?
    /// The take being rewritten: it must reach the field even when the rewriting fails.
    @ObservationIgnored private var pendingTake: String?
    /// A spoken correction or a changed tone, until the next key: delete brings back the words
    /// as they were.
    @ObservationIgnored private var spokenUndo: (inserted: String, original: String)?
    /// The last correction, while a delete right after it can still take it back.
    @ObservationIgnored private var undo: (typed: String, inserted: String)?
    /// The word that correction put in.
    @ObservationIgnored private var corrected = ""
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
    private static let habitsKey = "autocorrect.habits"
    private static let habitsClearedKey = "autocorrect.habitsCleared"

    init(store: SharedStore, dictionaryURL: URL = SharedSession.dictionaryURL) {
        self.store = store
        self.dictionaryURL = dictionaryURL
        autocorrect = Bundle.main.url(forResource: "lexicon", withExtension: "bin")
            .flatMap(Lexicon.init(url:)).map(Autocorrect.init(lexicon:))
        learned = Set(UserDefaults.standard.stringArray(forKey: Self.learnedKey) ?? [])
        habits = UserDefaults.standard.data(forKey: Self.habitsKey)
            .flatMap { try? JSONDecoder().decode(WordHabits.self, from: $0) } ?? WordHabits()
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
        areHabitsOn = store.areWordHabitsOn
        if let cleared = store.habitsCleared, cleared != UserDefaults.standard.object(forKey: Self.habitsClearedKey) as? Date {
            habits = WordHabits()
            saveHabits()
            UserDefaults.standard.set(cleared, forKey: Self.habitsClearedKey)
        }
        canStyle = (actions?.hasFullAccess() ?? false) && AIKey.read() != nil
        style = canStyle ? store.textStyle : .plain
        isChoosingStyle = false
        selectedWords = nil
        syncSelection()
        run = ""
        undo = nil
        takes = []
        offer = nil
        if actions?.hasFullAccess() ?? false {
            store.activeKeyboard = id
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
        if unsavedHabits > 0 { saveHabits() }
        rewriteTask?.cancel()
        rewriteTask = nil
        if pendingTake != nil {
            // Not inserted yet: the keyboard's next appearance takes it again while it is fresh.
            pendingTake = nil
            store.consumedTakeID -= 1
        }
        if display == .rewriting { display = .needsSession }
    }

    // MARK: Taps

    func micTapped() {
        guard let actions else { return }
        isChoosingStyle = false
        guard actions.hasFullAccess() else {
            display = .needsFullAccess
            return
        }
        store.activeKeyboard = id
        switch display {
        case .listening:
            DarwinNotifier.post(SessionCommand.stop.notificationName)
            display = .transcribing
        case .transcribing, .rewriting:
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
        if display == .rewriting {
            // The take stays as dictated, the selection as it was.
            rewriteTask?.cancel()
            finishRewriting(nil)
            return
        }
        DarwinNotifier.post(SessionCommand.cancel.notificationName)
        display = store.isSessionAlive() ? .ready : .needsSession
    }

    // MARK: Typing

    func handle(_ event: KeyEvent) {
        guard let actions else { return }
        offer = nil
        isChoosingStyle = false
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
        count(suggestion, startsSentence: typed.startsSentence)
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
        let usual = areHabitsOn ? habits.matches(typed.word) : []
        let guess = autocorrect.guess(typed, learned: kept, usual: usual)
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
        guard let autocorrect, let typed = wordAtCursor(), wasTyped(typed) else { return }
        guard let fixed = autocorrect.guess(typed, learned: kept).correction else {
            count(typed.word, startsSentence: typed.startsSentence)
            return
        }
        count(fixed, startsSentence: typed.startsSentence)
        replace(typed.word, with: fixed)
        undo = (typed.word, fixed + mark)
        corrected = fixed
    }

    /// A finished word, once per use.
    private func count(_ word: String, startsSentence: Bool) {
        guard areHabitsOn, let autocorrect else { return }
        habits.add(word, isKnown: autocorrect.knows(word), startsSentence: startsSentence)
        unsavedHabits += 1
        // iOS may end the keyboard without a word.
        if unsavedHabits >= 20 { saveHabits() }
    }

    private func saveHabits() {
        unsavedHabits = 0
        guard let data = try? JSONEncoder().encode(habits) else { return }
        UserDefaults.standard.set(data, forKey: Self.habitsKey)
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
            if canStyle, style != .plain {
                rewriteTake(text)
            } else {
                enter(plain)
                takes = Array(([text] + takes).prefix(Self.watchedTakes))
            }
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

    // MARK: Style

    func styleButtonTapped() {
        if case .message = display { restoreDisplay() }
        isChoosingStyle.toggle()
    }

    /// With a selection the style changes that text once; without one it is the tone of every
    /// take from now on.
    func styleTapped(_ picked: TextStyle) {
        isChoosingStyle = false
        if picked != .plain, !canStyle {
            guard actions?.hasFullAccess() ?? false else {
                display = .needsFullAccess
                return
            }
            show(StyleService.Failure.noKey.message)
            return
        }
        if let selection {
            rewriteSelection(selection, style: picked)
        } else {
            style = picked
            store.textStyle = picked
        }
    }

    private func rewriteTake(_ text: String) {
        pendingTake = text
        display = .rewriting
        rewriteTask = Task { [weak self, style] in
            let changed = await TextRewriter.rewritten(text, style: style)
            guard !Task.isCancelled else { return }
            self?.finishRewriting(changed)
        }
    }

    /// Puts the pending take in, as dictated when there is no changed text (nil: cancelled).
    private func finishRewriting(_ result: Result<String, StyleService.Failure>?) {
        rewriteTask = nil
        restoreDisplay()
        guard let take = pendingTake else { return }
        pendingTake = nil
        let before = actions?.textBefore()
        let plain = TextInsertion.text(take, before: before)
        run = ""
        undo = nil
        if case .success(let changed) = result {
            let inserted = TextInsertion.text(changed, before: before)
            enter(inserted)
            spokenUndo = inserted == plain ? nil : (inserted, plain)
            // Words the model chose are not misheard ones.
            takes = []
        } else {
            enter(plain)
            takes = Array(([take] + takes).prefix(Self.watchedTakes))
            if case .failure(let failure) = result { show(failure.message) }
        }
        suggest()
    }

    private func rewriteSelection(_ text: String, style: TextStyle) {
        guard text.count <= TextStyle.maxLength else {
            show(String(localized: "Zaznacz krótszy tekst (do \(TextStyle.maxLength) znaków)."))
            return
        }
        display = .rewriting
        rewriteTask = Task { [weak self] in
            let result = await TextRewriter.rewritten(text, style: style)
            guard !Task.isCancelled, let self else { return }
            self.rewriteTask = nil
            self.restoreDisplay()
            let changed: String
            switch result {
            case .success(let text): changed = text
            case .failure(let failure):
                self.show(failure.message)
                return
            }
            // The user may have moved on meanwhile.
            guard self.actions?.selectedText() == text else {
                self.show(String(localized: "Zaznaczenie się zmieniło. Zaznacz tekst jeszcze raz."))
                return
            }
            // Spaces around the selected words stay where they were.
            let inserted = String(text.prefix { $0.isWhitespace }) + changed
                + String(text.reversed().prefix { $0.isWhitespace }.reversed())
            self.selection = nil
            self.run = ""
            self.undo = nil
            self.takes = []
            self.selectedWords = nil
            self.enter(inserted)
            self.spokenUndo = (inserted, text)
            self.show(String(localized: "Gotowe. Usuń przywraca poprzedni tekst."))
            self.suggest()
        }
    }

    private func syncSelection() {
        let selected = actions?.selectedText()
        if let selected, let words = DictionaryTeaching.Selection(
            selected, before: actions?.textBefore() ?? "", after: actions?.textAfter() ?? ""
        ) {
            selectedWords = words
        }
        let text = canStyle ? selected : nil
        let fresh = (text ?? "").contains { !$0.isWhitespace } ? text : nil
        if fresh != selection { selection = fresh }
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
        if areHabitsOn {
            habits.remove(corrected)
            unsavedHabits += 1
        }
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
        guard !takes.isEmpty || selectedWords != nil else { return }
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
        // While words are selected the text around them lacks them.
        guard (actions.selectedText() ?? "").isEmpty else { return }
        let isNew = { [declined, dictionaryWords] (fix: TermCorrection) in
            !declined.contains(fix) && !dictionaryWords.contains(fix.misheard.lowercased())
        }
        if let selectedWords,
           let fix = DictionaryTeaching.fix(of: selectedWords, visible: visible, isRealWord: autocorrect.knows), isNew(fix) {
            offer = fix
            return
        }
        offer = takes.lazy
            .flatMap { DictionaryTeaching.fixes(delivered: $0, visible: visible, isRealWord: autocorrect.knows) }
            .first(where: isNew)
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
        fade(message)
    }

    private func show(_ text: String) {
        display = .message(text)
        fade(.message(text))
    }

    private func fade(_ message: Display) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.display == message else { return }
            self.restoreDisplay()
        }
    }

    private func restoreDisplay() {
        guard actions?.hasFullAccess() ?? false else {
            display = .needsFullAccess
            return
        }
        display = store.isSessionAlive() ? .ready : .needsSession
    }

    /// The same pair is not offered again.
    func offerDeclined() {
        if let offer { declined.insert(offer) }
        offer = nil
    }

    /// The system says the text or the cursor changed.
    func textDidChange() {
        guard let actions else { return }
        syncSelection()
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
        // The take or the selection comes first; `restoreDisplay` catches up after it.
        guard display != .rewriting else { return }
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
            if store.consumeTake(state.takeID, by: id) {
                let fresh = state.finishedAt.map { Date.now.timeIntervalSince($0) <= SharedSession.resultFreshness } ?? false
                if fresh, state.phase == .done, let text = state.text {
                    insertTake(text)
                    run = ""
                    undo = nil
                    suggest()
                    watchTakes()
                    if display == .rewriting { return }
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
        case .needsFullAccess, .message, .rewriting:
            break
        }
    }
}
