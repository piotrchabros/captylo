import CryptoKit
import Foundation

/// One thing the user's devices share. It leaves the device only inside `SyncCipher`.
struct SyncRecord: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable {
        /// What the user dictated, before any AI.
        case dictation
        /// The user's own words from a connected conversation.
        case conversation
        /// A word picked in "Bogactwo słów".
        case learning
        /// A word never to suggest replacements for.
        case hidden
    }

    var kind: Kind
    var id: String
    var date: Date
    var text = ""
    var learning: LearningWord?
    /// "Mac" or "iPhone": where it was said.
    var origin = ""
    /// Deleted by the user: replaces the record on the server, so its text is gone there too.
    var isRemoved = false

    var key: String { "\(kind.rawValue):\(id)" }

    /// The same content gives the same digest on every device; where it was said is not content.
    var digest: String {
        struct Content: Encodable {
            var key: String
            var date: Date
            var text: String
            var learning: LearningWord?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(Content(key: key, date: date, text: text, learning: learning))) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func removal(of kind: Kind, id: String) -> SyncRecord {
        SyncRecord(kind: kind, id: id, date: .distantPast, isRemoved: true)
    }
}
