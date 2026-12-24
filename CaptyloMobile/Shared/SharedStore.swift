import Foundation

/// App Group defaults shared by the app and the keyboard. The keyboard reads them only with
/// full access ("Pełny dostęp"), which iOS requires for the shared container.
struct SharedStore: @unchecked Sendable {
    private enum Key {
        static let state = "keyboard.state"
        static let heartbeat = "keyboard.heartbeat"
        static let languageMode = "keyboard.languageMode"
        static let lastDetectedLanguage = "keyboard.lastDetectedLanguage"
        static let consumedTakeID = "keyboard.consumedTakeID"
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

    var languageMode: LanguageMode {
        get { defaults.string(forKey: Key.languageMode).flatMap(LanguageMode.init(rawValue:)) ?? .auto }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.languageMode) }
    }

    /// "pl" or "en", the language of the last take; the fallback when detection goes elsewhere.
    var lastDetectedLanguage: String? {
        get { defaults.string(forKey: Key.lastDetectedLanguage) }
        nonmutating set { defaults.set(newValue, forKey: Key.lastDetectedLanguage) }
    }

    /// The last take the keyboard handled (inserted or showed the error of), across keyboard instances.
    var consumedTakeID: Int {
        get { defaults.integer(forKey: Key.consumedTakeID) }
        nonmutating set { defaults.set(newValue, forKey: Key.consumedTakeID) }
    }
}
