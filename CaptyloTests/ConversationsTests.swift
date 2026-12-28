import Foundation
import Testing
@testable import Captylo

struct ConversationsTests {
    private static let now = Date(timeIntervalSince1970: 1_798_455_600)
    private static let calendar = ConversationConnection(
        id: "cal.example.com#7", kind: .calendar, endpoint: URL(string: "https://cal.example.com/api/mcp")!, ownName: "Łukasz Żak"
    )

    private actor Saved {
        var conversations: [SpokenConversation] = []
        func add(_ conversation: SpokenConversation) { conversations.append(conversation) }
    }

    private static func json(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }

    // MARK: Own speech

    @Test func onlyLinesSignedWithTheUsersNameAreKept() {
        let lines = OwnSpeech.lines(ofTimedTranscript: """
        [00:01] Łukasz Żak: Dzień dobry: zaczynajmy
        drugi wiersz
        [00:09] Anna Lis: To jest tajne
        [1:02:03] Lukasz Zak (Firma): Kończymy
        [1:02:09] Speaker 0: Nie wiadomo kto
        """)
        #expect(lines.count == 4)
        #expect(OwnSpeech.text(of: lines, name: "Łukasz Żak") == "Dzień dobry: zaczynajmy drugi wiersz\nKończymy")
        #expect(OwnSpeech.text(of: lines, name: " ").isEmpty)
    }

    // MARK: Reading

    @Test func readsNewCalendarMeetingsPageByPage() async throws {
        let reader = ConversationReader(kind: .calendar) { tool, arguments in
            switch (tool, arguments["bookingUid"]?.stringValue, arguments["cursor"]?.intValue) {
            case ("list_recorded_meetings", _, _):
                return try Self.json(#"""
                {"meetings":[
                  {"uid":"new","title":"Oferta","startTime":"2026-12-27T10:00:00.000Z","transcript":{"a":1}},
                  {"uid":"pending","title":"Bez zapisu","startTime":"2026-12-26T10:00:00.000Z","transcript":null},
                  {"uid":"known","title":"Znane","startTime":"2026-12-25T10:00:00.000Z","transcript":{"a":1}},
                  {"uid":"old","title":"Stare","startTime":"2026-01-01T10:00:00.000Z","transcript":{"a":1}}],"nextOffset":20}
                """#)
            case ("get_transcript", "new", nil):
                return try Self.json(#"{"transcript":"[00:01] Łukasz Żak: raz\n[00:02] Anna Lis: nie","nextCursor":2}"#)
            case ("get_transcript", "new", 2):
                return try Self.json(#"{"transcript":"[00:03] Łukasz Żak: dwa","nextCursor":null}"#)
            default:
                throw ConversationError.unreadable
            }
        }
        let saved = Saved()
        try await reader.read(Self.calendar, since: Self.now.addingTimeInterval(-30 * 86_400), known: ["cal.example.com/known"]) { await saved.add($0) }
        let conversations = await saved.conversations
        #expect(conversations.map(\.id) == ["cal.example.com/new"])
        #expect(conversations.first?.text == "raz\ndwa")
        #expect(conversations.first?.title == "Oferta")
    }

    @Test func readsPocketRecordingsAndSkipsOnesNotTranscribedYet() async throws {
        let reader = ConversationReader(kind: .pocket) { _, arguments in
            if arguments["cursor"] == nil {
                return try Self.json(#"""
                {"data":{"meta":{"hasMore":true,"nextCursor":"c"},"recordings":[
                  {"recordingId":"1","recordingTitle":"A","recordingDate":"2026-12-28T09:08:44.000Z","transcriptSegments":[]},
                  {"recordingId":"2","recordingTitle":"B","recordingDate":"2026-12-27T09:08:44.000Z","transcriptSegments":[
                    {"speaker":"Jan Nowak","text":"moje","start":0,"end":1.5},{"speaker":"Speaker 1","text":"cudze","start":2,"end":3}]}]}}
                """#)
            }
            return try Self.json(#"{"data":{"meta":{"hasMore":false},"recordings":[]}}"#)
        }
        let pocket = ConversationConnection(id: "p", kind: .pocket, endpoint: ConversationConnection.pocketEndpoint, ownName: "Jan Nowak")
        let saved = Saved()
        try await reader.read(pocket, since: Self.now, known: []) { await saved.add($0) }
        #expect(await saved.conversations.map(\.text) == ["moje"])
    }

    @Test func calendarAddressesAreHTTPSOnly() {
        #expect(ConversationConnection.calendarEndpoint(" Cal.example.com ")?.absoluteString == "https://cal.example.com/api/mcp")
        #expect(ConversationConnection.calendarEndpoint("https://cal.example.com/me?x=1")?.absoluteString == "https://cal.example.com/api/mcp")
        #expect(ConversationConnection.calendarEndpoint("http://cal.example.com") == nil)
        #expect(ConversationConnection.calendarEndpoint("kalendarz") == nil)
    }

    // MARK: MCP

    @Test func answersComeAsJSONOrAsAnEventStream() throws {
        let body = #"{"jsonrpc":"2.0","id":3,"result":{"content":[{"type":"text","text":"{\"a\":1}"},{"type":"text","text":"_turn_id: x"}]}}"#
        let stream = "event: message\r\ndata: {\"jsonrpc\":\"2.0\",\"method\":\"ping\"}\r\n\r\nevent: message\r\ndata: \(body)\r\n\r\n"
        for data in [Data(body.utf8), Data(stream.utf8)] {
            let result = try #require(MCPClient.message(in: data, id: 3)?["result"])
            #expect(MCPClient.toolValue(result)?["a"]?.intValue == 1)
        }
        #expect(MCPClient.toolValue(try Self.json(#"{"isError":true,"content":[{"type":"text","text":"{\"a\":1}"}]}"#)) == nil)
    }

    @Test func theSignInPageGetsAChallengeAndNeverTheVerifier() throws {
        // RFC 7636, appendix B.
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        #expect(MCPSignIn.challenge(verifier) == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let server = MCPSignIn.Server(
            resource: URL(string: "https://a.example/mcp")!, authorizationEndpoint: URL(string: "https://a.example/authorize")!,
            tokenEndpoint: URL(string: "https://a.example/token")!, registrationEndpoint: URL(string: "https://a.example/register")!
        )
        let page = try #require(MCPSignIn.authorizationURL(
            server, clientID: "c", redirect: URL(string: "http://127.0.0.1:5000/callback")!, scope: "a b", state: "s", verifier: verifier
        ))
        #expect(!page.absoluteString.contains(verifier))
        #expect(page.absoluteString.contains("code_challenge_method=S256"))
        #expect(String(decoding: MCPSignIn.form(["b": "x+y&z", "a": "1"]), as: UTF8.self) == "a=1&b=x%2By%26z")
    }

    @Test func theLoopbackTakesOnlyTheCodeWithItsState() async throws {
        let callback = try LoopbackCallback()
        defer { callback.stop() }
        let address = try await callback.start()
        #expect(address.host() == "127.0.0.1")
        async let code = callback.code(state: "good", timeout: .seconds(10))
        for query in ["code=evil&state=bad", "code=right&state=good"] {
            _ = try await URLSession.shared.data(from: URL(string: "\(address.absoluteString)?\(query)")!)
        }
        #expect(try await code == "right")
    }

    @Test func aCancelledSignInFreesThePortAndCanStartAgain() async throws {
        let base = StubURLProtocol.register { request in
            let root = "https://\(request.url?.host() ?? "")"
            switch request.url?.path() ?? "" {
            case let path where path.contains("oauth-protected-resource"):
                return .json(#"{"resource":"\#(root)/mcp","authorization_servers":["\#(root)"]}"#)
            case let path where path.contains("oauth-authorization-server"):
                return .json(#"{"authorization_endpoint":"\#(root)/authorize","token_endpoint":"\#(root)/token","registration_endpoint":"\#(root)/register"}"#)
            case "/register": return .json(#"{"client_id":"c"}"#)
            default: return .json(#"{"access_token":"t"}"#)
            }
        }
        defer { StubURLProtocol.unregister(base) }
        let signIn = MCPSignIn(session: StubURLProtocol.makeSession())
        let (pages, opened) = AsyncStream<URL>.makeStream()
        var page = pages.makeAsyncIterator()
        func start() -> Task<MCPCredential, any Error> {
            Task { try await signIn.signIn(to: base, scope: "s") { opened.yield($0) } }
        }
        func query(_ name: String, of url: URL) -> String? {
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
        }

        let first = start()
        let firstPage = try #require(await page.next())
        let oldCallback = try #require(query("redirect_uri", of: firstPage).flatMap(URL.init(string:)))
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        // The listener closes on its own queue.
        var isClosed = false
        for _ in 0..<40 where !isClosed {
            isClosed = (try? await URLSession.shared.data(from: oldCallback)) == nil
            if !isClosed { try await Task.sleep(for: .milliseconds(50)) }
        }
        #expect(isClosed)

        let second = start()
        let secondPage = try #require(await page.next())
        let callback = try #require(query("redirect_uri", of: secondPage))
        let state = try #require(query("state", of: secondPage))
        _ = try await URLSession.shared.data(from: try #require(URL(string: "\(callback)?code=ok&state=\(state)")))
        #expect(try await second.value.accessToken == "t")
    }

    // MARK: Tips

    @Test func tipsMustQuoteTheSpeech() {
        let speech = "No i musimy to zrobić, żeby było zrobione dobrze."
        let reply = """
        ```json
        [{"said":"musimy to zrobić","better":"zajmijmy się tym","why":"Krócej."},
         {"said":"nigdy tego nie było","better":"x","why":"y"},
         {"said":"było zrobione dobrze","better":"było zrobione dobrze","why":"To samo."}]
        ```
        """
        #expect(SpeechAdvisor.tips(in: reply, said: speech).map(\.said) == ["musimy to zrobić"])
        #expect(SpeechAdvisor.tips(in: "Nie wiem", said: speech).isEmpty)
    }

    @Test func theExcerptKeepsTheLongestTurnsInOrder() {
        let long = Array(repeating: "słowo", count: 900).joined(separator: " ")
        let text = "tak jasne\npierwsze zdanie ma na pewno sześć słów\n\(long)\n\(long)\ndrugie zdanie też ma na pewno sześć słów"
        let excerpt = SpeechAdvisor.excerpt(text)
        #expect(excerpt.count <= SpeechAdvisor.excerptLimit)
        #expect(excerpt.split(separator: "\n").map { $0.prefix(8) } == ["pierwsze", "słowo sł", "drugie z"])
    }

    @MainActor
    @Test func tipsAreAskedOnceForRecentSpeechOnly() async {
        let url = FileManager.default.temporaryDirectory.appending(path: "conversations-\(UUID().uuidString)/conversations.json")
        let store = ConversationStore(fileURL: url)
        store.add(Self.calendar)
        let speech = Array(repeating: "musimy to zrobić dobrze i szybko dla klienta", count: 8).joined(separator: "\n")
        func conversation(_ id: String, days: Double, text: String) -> SpokenConversation {
            SpokenConversation(id: id, connectionID: Self.calendar.id, date: Self.now.addingTimeInterval(-days * 86_400), title: id, text: text)
        }
        store.add(conversation("recent", days: 1, text: speech), now: Self.now)
        store.add(conversation("silent", days: 1, text: ""), now: Self.now)
        store.add(conversation("old", days: 20, text: speech), now: Self.now)
        let advisor = SpeechAdvisor { _, _ in
            .enhanced(text: #"[{"said":"musimy to zrobić","better":"zajmijmy się tym","why":"Krócej."}]"#, ms: 1, model: "m")
        }
        let sync = ConversationSync(store: store, keyStore: .inMemory(), advisor: advisor, isOffline: true, learning: { [] })
        store.wantsTips = false
        await sync.writeTips(now: Self.now)
        #expect(store.conversations.allSatisfy { $0.tips == nil })
        store.wantsTips = true
        await sync.writeTips(now: Self.now)
        #expect(store.conversations.filter { $0.tips?.count == 1 }.map(\.id) == ["recent"])

        let reopened = ConversationStore(fileURL: url)
        #expect(reopened.conversations == store.conversations)
        sync.disconnect(Self.calendar)
        #expect(ConversationStore(fileURL: url).conversations.isEmpty)
    }
}
