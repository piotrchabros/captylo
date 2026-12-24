import Foundation
import Observation

/// The keyboard's state: typing (`TypingState`) and dictation. It never records and never talks to the network: it sends commands to
/// the app (`SessionCommand`), reads `KeyboardState` from the App Group and inserts each
/// finished take once (`SharedStore.consumedTakeID`).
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
    var showsGlobe = true

    @ObservationIgnored var actions: KeyboardActions?
    @ObservationIgnored private let store: SharedStore
    @ObservationIgnored private var notifier: DarwinNotifier?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var deleteTask: Task<Void, Never>?

    init(store: SharedStore) {
        self.store = store
    }

    func appear(startsWithNumbers: Bool) {
        typing = TypingState()
        typing.page = startsWithNumbers ? .numbers : .letters
        syncShift()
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
        if case .space = event {
            if typing.spaceTapped(before: actions.textBefore()) {
                actions.deleteBackward()
                enter(". ")
            } else {
                enter(" ")
            }
            return
        }
        typing.otherKeyTapped()
        switch event {
        case .insert(let text):
            enter(typing.cased(text))
        case .newline:
            typing.page = .letters
            enter("\n")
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
    }

    /// The system says the text or the cursor changed.
    func textDidChange() {
        guard let actions else { return }
        typing.systemReportedChange(before: actions.textBefore(), capitalization: actions.capitalization())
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
        actions?.deleteBackward()
        syncShift()
        deleteTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                self?.actions?.deleteBackward()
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
                    enter(TextInsertion.text(text, before: actions?.textBefore()))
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
