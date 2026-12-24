import Foundation

/// The contract between the keyboard extension and the Captylo app on iOS. A keyboard cannot use
/// the microphone, so the app records: the keyboard opens it once to start a dictation session
/// (`startURL`), the app keeps the audio engine running in the background, and every later take
/// is driven by Darwin notifications (`SessionCommand`) plus the state in the App Group
/// (`SharedStore`). The app answers with `stateChanged` after each state write.
enum SharedSession {
    static let appGroup = "group.com.captylo.ios"
    static let urlScheme = "captylo"
    /// Opened by the keyboard when no session runs: the app starts one and asks the user to go back.
    static let startURL = URL(string: "captylo://keyboard/start")!
    /// Posted by the app after every write of `KeyboardState`.
    static let stateChanged = "com.captylo.ios.state"
    /// How often the running app stamps `SharedStore.heartbeat`.
    static let heartbeatInterval: Duration = .seconds(1)
    /// A heartbeat older than this means the session is gone (the app ended it or iOS killed it).
    static let heartbeatTimeout: TimeInterval = 4
    /// A finished take is inserted only this long after it finished, so a result never lands in
    /// a field the user opened much later.
    static let resultFreshness: TimeInterval = 60

    static func isStartURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == urlScheme && url.host()?.lowercased() == "keyboard" && url.path() == "/start"
    }
}

/// What the keyboard asks the app to do.
enum SessionCommand: String, CaseIterable, Sendable {
    /// Start a take (the session must be running).
    case start
    /// End the take and transcribe it.
    case stop
    /// Drop the take or the running transcription.
    case cancel

    var notificationName: String { "com.captylo.ios.command.\(rawValue)" }

    init?(notificationName: String) {
        guard let match = SessionCommand.allCases.first(where: { $0.notificationName == notificationName }) else { return nil }
        self = match
    }
}

/// The dictation language: auto detect (Polish and English expected), or one pinned language.
enum LanguageMode: String, Codable, CaseIterable, Sendable {
    case auto
    case polish = "pl"
    case english = "en"

    /// The `language_code` of the request; nil lets the cloud detect it.
    var requestLanguage: String? {
        switch self {
        case .auto: return nil
        case .polish, .english: return rawValue
        }
    }

    /// The keyboard's chip cycles auto -> PL -> EN.
    var next: LanguageMode {
        switch self {
        case .auto: return .polish
        case .polish: return .english
        case .english: return .auto
        }
    }

    /// Short label of the keyboard's chip; language codes are never translated.
    var shortLabel: String {
        switch self {
        case .auto: return String(localized: "Auto")
        case .polish: return "PL"
        case .english: return "EN"
        }
    }
}

/// The state the app writes and the keyboard reads.
struct KeyboardState: Codable, Sendable, Equatable {
    enum Phase: String, Codable, Sendable {
        /// The session waits for a take (or none runs: see `SharedStore.isSessionAlive`).
        case idle
        case listening
        case transcribing
        /// `text` holds the take `takeID`.
        case done
        /// `errorMessage` says why take `takeID` failed.
        case failed
    }

    var phase: Phase = .idle
    /// Bumped for every finished or failed take; the keyboard acts on each id once.
    var takeID = 0
    var text: String?
    var errorMessage: String?
    /// When the current take started (the keyboard shows its length).
    var startedAt: Date?
    /// When take `takeID` finished.
    var finishedAt: Date?
}
