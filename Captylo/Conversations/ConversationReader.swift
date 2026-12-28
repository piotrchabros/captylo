import Foundation

/// Reads recorded conversations from one service and keeps only the user's own words.
struct ConversationReader: Sendable {
    /// The account behind a new sign-in.
    struct Owner: Sendable, Equatable {
        var id: String
        var name: String
    }

    let kind: ConversationConnection.Kind
    /// Calls a tool of the service (`MCPClient.call`; canned answers in tests).
    let call: @Sendable (_ tool: String, _ arguments: [String: JSONValue]) async throws -> JSONValue

    static func scope(_ kind: ConversationConnection.Kind) -> String {
        switch kind {
        case .pocket: "mcp:read"
        case .calendar: "READ_PROFILE READ_NOTETAKER"
        }
    }

    func owner() async throws -> Owner {
        switch kind {
        case .pocket:
            let data = try await call("get_account_info", [:])["data"]
            guard let id = data?["userId"]?.stringValue, let name = data?["displayName"]?.stringValue else { throw ConversationError.unreadable }
            return Owner(id: id, name: name)
        case .calendar:
            let me = try await call("whoami", [:])
            guard let id = me["id"]?.intValue, let name = me["name"]?.stringValue else { throw ConversationError.unreadable }
            return Owner(id: String(id), name: name)
        }
    }

    /// Conversations since `date` that are not in `known`, newest first, each handed over as soon as
    /// it is read. One without a transcript yet is left for the next sync.
    func read(
        _ connection: ConversationConnection,
        since date: Date,
        known: Set<String>,
        save: @Sendable (SpokenConversation) async -> Void
    ) async throws {
        switch kind {
        case .pocket: try await readPocket(connection, since: date, known: known, save: save)
        case .calendar: try await readCalendar(connection, since: date, known: known, save: save)
        }
    }

    private func readPocket(_ connection: ConversationConnection, since date: Date, known: Set<String>,
                            save: @Sendable (SpokenConversation) async -> Void) async throws {
        var arguments: [String: JSONValue] = ["recordingDateAfter": .string(date.formatted(.iso8601))]
        while true {
            let data = try await call("search_pocket_conversations", arguments)["data"]
            guard let recordings = data?["recordings"]?.arrayValue else { throw ConversationError.unreadable }
            for recording in recordings {
                guard let uid = recording["recordingId"]?.stringValue, !known.contains(Self.id(connection, uid)),
                      let started = recording["recordingDate"]?.stringValue.flatMap(Self.date),
                      let segments = recording["transcriptSegments"]?.arrayValue, !segments.isEmpty else { continue }
                let lines = segments.map {
                    OwnSpeech.Line(speaker: $0["speaker"]?.stringValue ?? "", text: $0["text"]?.stringValue ?? "")
                }
                await save(Self.conversation(connection, uid: uid, date: started, title: recording["recordingTitle"]?.stringValue, lines: lines))
            }
            guard data?["meta"]?["hasMore"]?.boolValue == true, let next = data?["meta"]?["nextCursor"]?.stringValue,
                  arguments["cursor"] != .string(next) else { return }
            arguments["cursor"] = .string(next)
        }
    }

    private func readCalendar(_ connection: ConversationConnection, since date: Date, known: Set<String>,
                              save: @Sendable (SpokenConversation) async -> Void) async throws {
        // Newest first, but a page may hold no recorded meeting and so no date to stop at: the
        // page count bounds a calendar with years of bookings.
        var offset = 0
        for _ in 0..<Self.calendarPages {
            let page = try await call("list_recorded_meetings", ["limit": .int(20), "offset": .int(offset)])
            guard let meetings = page["meetings"]?.arrayValue else { throw ConversationError.unreadable }
            for meeting in meetings {
                guard let uid = meeting["uid"]?.stringValue, let started = meeting["startTime"]?.stringValue.flatMap(Self.date) else { continue }
                if started < date { return }
                guard !known.contains(Self.id(connection, uid)), meeting["transcript"]?.objectValue != nil else { continue }
                let lines = try await transcript(of: uid)
                if !lines.isEmpty {
                    await save(Self.conversation(connection, uid: uid, date: started, title: meeting["title"]?.stringValue, lines: lines))
                }
            }
            guard let next = page["nextOffset"]?.intValue, next > offset else { return }
            offset = next
        }
    }

    private static let calendarPages = 25

    private func transcript(of uid: String) async throws -> [OwnSpeech.Line] {
        var lines: [OwnSpeech.Line] = []
        var cursor: Int?
        while true {
            var arguments: [String: JSONValue] = ["bookingUid": .string(uid), "limit": .int(500)]
            arguments["cursor"] = cursor.map { .int($0) }
            let page = try await call("get_transcript", arguments)
            guard let text = page["transcript"]?.stringValue else { throw ConversationError.unreadable }
            lines += OwnSpeech.lines(ofTimedTranscript: text)
            guard let next = page["nextCursor"]?.intValue, next != cursor else { return lines }
            cursor = next
        }
    }

    // MARK: Pure

    static func id(_ connection: ConversationConnection, _ uid: String) -> String {
        "\(connection.endpoint.host() ?? connection.id)/\(uid)"
    }

    static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }

    private static func conversation(_ connection: ConversationConnection, uid: String, date: Date, title: String?, lines: [OwnSpeech.Line]) -> SpokenConversation {
        SpokenConversation(id: id(connection, uid), connectionID: connection.id, date: date, title: title ?? "",
                           text: OwnSpeech.text(of: lines, name: connection.ownName))
    }
}
