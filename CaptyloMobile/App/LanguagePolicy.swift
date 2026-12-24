import Foundation

/// Polish and English first, detected by the cloud. The cloud picks from about a hundred
/// languages and cannot be limited to two, so a short take can come back as another language;
/// that take is sent once more with the fallback language pinned.
enum LanguagePolicy {
    /// What to do with a take sent for auto detection.
    enum Decision: Equatable, Sendable {
        /// Keep it; `detected` is "pl" or "en", nil when the cloud did not say.
        case accept(detected: String?)
        /// Send it again with this language.
        case retry(language: String)
    }

    /// "pl" or "en" for the cloud's code ("pol", "eng", "pl", "en-US"...); nil for any other language.
    static func supportedCode(_ code: String?) -> String? {
        guard let raw = code?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else { return nil }
        let base = raw.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? raw
        switch base {
        case "pl", "pol": return "pl"
        case "en", "eng": return "en"
        default: return nil
        }
    }

    static func decide(detectedCode: String?, fallback: String) -> Decision {
        guard let detectedCode, !detectedCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .accept(detected: nil)
        }
        if let supported = supportedCode(detectedCode) {
            return .accept(detected: supported)
        }
        return .retry(language: fallback)
    }

    /// The language of the last take, else the first of the phone's languages that is Polish or
    /// English, else Polish.
    static func fallbackLanguage(lastDetected: String?, preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        if let last = supportedCode(lastDetected) {
            return last
        }
        return preferredLanguages.lazy.compactMap(supportedCode).first ?? "pl"
    }
}
