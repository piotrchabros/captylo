import Foundation

/// App Group defaults shared by the app and the keyboard. The keyboard reads them only with
/// full access ("Pełny dostęp"), which iOS requires for the shared container.
struct SharedStore: @unchecked Sendable {
    private enum Key {
        static let state = "keyboard.state"
        static let heartbeat = "keyboard.heartbeat"
        static let autocorrect = "keyboard.autocorrect"
        static let spokenEdits = "keyboard.spokenEdits"
        static let wordHabits = "keyboard.wordHabits"
        static let habitsCleared = "keyboard.habitsCleared"
        static let spokenEmoji = "keyboard.spokenEmoji"
        static let textStyle = "keyboard.textStyle"
        static let vocabulary = "app.vocabulary"
        static let consumedTakeID = "keyboard.consumedTakeID"
        static let activeKeyboard = "keyboard.active"
    }

    let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The App Group suite; the standard defaults when the group is missing (nothing is shared
    /// then, which the keyboard shows as "no session").
    static func appGroup() -> SharedStore {
        SharedStore(defaults: UserDefaults(suiteName: SharedSession.appGroup) ?? .standard)
    }

    func readState() -> KeyboardState {
        guard let data = defaults.data(forKey: Key.state),
              let state = try? JSONDecoder().decode(KeyboardState.self, from: data) else { return KeyboardState() }
        return state
    }

    func writeState(_ state: KeyboardState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: Key.state)
    }

    /// The running app's last stamp; nil when no session runs.
    var heartbeat: Date? {
        get {
            let value = defaults.double(forKey: Key.heartbeat)
            return value > 0 ? Date(timeIntervalSince1970: value) : nil
        }
        nonmutating set {
            if let newValue {
                defaults.set(newValue.timeIntervalSince1970, forKey: Key.heartbeat)
            } else {
                defaults.removeObject(forKey: Key.heartbeat)
            }
        }
    }

    func isSessionAlive(now: Date = .now) -> Bool {
        guard let heartbeat else { return false }
        let age = now.timeIntervalSince(heartbeat)
        return age >= -1 && age <= SharedSession.heartbeatTimeout
    }

    /// On unless the user turned it off in the app; without full access the keyboard cannot
    /// read the switch and corrects.
    var isAutocorrectOn: Bool {
        get { defaults.object(forKey: Key.autocorrect) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.autocorrect) }
    }

    /// Whether "a nie, jednak ..." changes the text (`SpokenEdits`); on unless turned off.
    var areSpokenEditsOn: Bool {
        get { defaults.object(forKey: Key.spokenEdits) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.spokenEdits) }
    }

    /// Whether the keyboard counts typed words and offers the usual ones first (`WordHabits`).
    var areWordHabitsOn: Bool {
        get { defaults.object(forKey: Key.wordHabits) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.wordHabits) }
    }

    /// When the user asked in the app to forget the words. The keyboard keeps them where the app
    /// cannot reach, and forgets them the next time it opens.
    var habitsCleared: Date? {
        get { defaults.object(forKey: Key.habitsCleared) as? Date }
        nonmutating set { defaults.set(newValue, forKey: Key.habitsCleared) }
    }

    /// Whether "wink" writes 😉 (`SpokenEmoji`); on unless turned off.
    var isSpokenEmojiOn: Bool {
        get { defaults.object(forKey: Key.spokenEmoji) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.spokenEmoji) }
    }

    /// The tone every dictated text gets (`TextStyle`); `plain` until the user picks one.
    var textStyle: TextStyle {
        get { defaults.string(forKey: Key.textStyle).flatMap(TextStyle.init(rawValue:)) ?? .plain }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.textStyle) }
    }

    /// Whether the app counts the dictated words for "Bogactwo słów"; on unless turned off.
    var isVocabularyOn: Bool {
        get { defaults.object(forKey: Key.vocabulary) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.vocabulary) }
    }

    /// The last take the keyboard handled (inserted or showed the error of), across keyboard instances.
    var consumedTakeID: Int {
        get { defaults.integer(forKey: Key.consumedTakeID) }
        nonmutating set { defaults.set(newValue, forKey: Key.consumedTakeID) }
    }

    /// The keyboard the user is in: the last one that appeared or whose mic was tapped. iOS keeps
    /// the keyboard of a covered field (Spotlight under the app it opened) alive, and that one
    /// hears about every take too.
    var activeKeyboard: String? {
        get { defaults.string(forKey: Key.activeKeyboard) }
        nonmutating set { defaults.set(newValue, forKey: Key.activeKeyboard) }
    }

    /// True once per take, and only for the keyboard the user is in.
    func consumeTake(_ takeID: Int, by keyboard: String) -> Bool {
        guard takeID > consumedTakeID, activeKeyboard == keyboard else { return false }
        consumedTakeID = takeID
        return true
    }
}
