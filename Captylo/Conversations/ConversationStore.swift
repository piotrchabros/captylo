import Foundation
import Observation

/// `conversations.json`: the connected services and what the user said in the conversations read
/// from them. Other people's words are never in it.
@MainActor
@Observable
final class ConversationStore {
    private struct File: Codable {
        var connections: [ConversationConnection] = []
        var conversations: [SpokenConversation] = []
        var wantsTips = true
    }

    /// Days a conversation is kept: what the longest range of "Bogactwo słów" compares, and some more.
    static let dayLimit = 400

    private var file: File
    @ObservationIgnored private let fileURL: URL

    var connections: [ConversationConnection] { file.connections }
    /// Newest first.
    var conversations: [SpokenConversation] { file.conversations }

    /// "Porady po każdej rozmowie".
    var wantsTips: Bool {
        get { file.wantsTips }
        set {
            file.wantsTips = newValue
            save()
        }
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        guard let data = try? Data(contentsOf: fileURL) else {
            file = File()
            return
        }
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            Log.data.error("Conversations file unreadable, set aside: \(error.localizedDescription, privacy: .public)")
            file = File()
            try? data.write(to: fileURL.appendingPathExtension("broken"), options: .atomic)
        }
    }

    func add(_ connection: ConversationConnection) {
        file.connections.removeAll { $0.id == connection.id }
        file.connections.append(connection)
        save()
    }

    /// Forgets the service and everything read from it.
    func remove(_ connection: ConversationConnection) {
        file.connections.removeAll { $0.id == connection.id }
        file.conversations.removeAll { $0.connectionID == connection.id }
        save()
    }

    func markSynced(_ id: String, at date: Date) {
        guard let index = file.connections.firstIndex(where: { $0.id == id }) else { return }
        file.connections[index].syncedAt = date
        save()
    }

    /// Ignored when its service was disconnected meanwhile.
    func add(_ conversation: SpokenConversation, now: Date = .now) {
        guard file.connections.contains(where: { $0.id == conversation.connectionID }),
              !file.conversations.contains(where: { $0.id == conversation.id }) else { return }
        let oldest = now.addingTimeInterval(-Double(Self.dayLimit) * 86_400)
        file.conversations.append(conversation)
        file.conversations.removeAll { $0.date < oldest }
        file.conversations.sort { $0.date > $1.date }
        save()
    }

    func setTips(_ tips: [SpeechTip], for id: String) {
        guard let index = file.conversations.firstIndex(where: { $0.id == id }) else { return }
        file.conversations[index].tips = tips
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(file).write(to: fileURL, options: .atomic)
        } catch {
            Log.data.error("Conversations save failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
