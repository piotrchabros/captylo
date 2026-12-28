import Foundation

/// Something the user said and a better way to say it.
struct SpeechTip: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Word for word from the conversation.
    var said: String
    var better: String
    var why: String

    var id: String { said }
}
