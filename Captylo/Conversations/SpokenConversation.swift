import Foundation

/// One conversation, reduced to what the user said in it. The other people's words are dropped
/// while importing and never saved.
struct SpokenConversation: Codable, Sendable, Equatable, Identifiable {
    /// The server and its recording id, so one meeting seen from two accounts counts once.
    var id: String
    var connectionID: String
    var date: Date
    var title: String
    /// The user's own lines, one per turn; empty when the service signed none with their name.
    var text: String
    /// nil until the AI has looked at it.
    var tips: [SpeechTip]?
}
