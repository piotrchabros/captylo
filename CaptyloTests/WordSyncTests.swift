import AppKit
import CoreImage
import Foundation
import Testing
@testable import Captylo

/// The sync engine against a server in memory that behaves like `selfhost/sync_server.py`.
struct WordSyncTests {
    private actor Server {
        var epoch = "one"
        private var seq = 0
        private(set) var items: [String: SyncItem] = [:]

        func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
            struct Body: Codable { var items: [SyncItem] }
            struct Page: Encodable { var epoch: String; var items: [SyncItem]; var more: Bool }
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if let body = request.httpBody {
                for var item in try JSONDecoder().decode(Body.self, from: body).items {
                    seq += 1
                    item.seq = seq
                    items[item.id] = item
                }
                return (try JSONEncoder().encode(Page(epoch: epoch, items: [], more: false)), response)
            }
            let after = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value.flatMap(Int.init) ?? 0
            let rest = items.values.filter { ($0.seq ?? 0) > after }.sorted { ($0.seq ?? 0) < ($1.seq ?? 0) }
            return (try JSONEncoder().encode(Page(epoch: epoch, items: Array(rest.prefix(2)), more: rest.count > 2)), response)
        }

        func reset() {
            epoch = "two"
            items = [:]
            seq = 0
        }
    }

    private actor Device {
        private(set) var records: [String: SyncRecord] = [:]
        private(set) var removed: Set<String> = []
        private let engine = SyncEngine(fileURL: FileManager.default.temporaryDirectory.appending(path: "sync-\(UUID().uuidString)/sync.json"))
        private let client: SyncClient

        init(_ link: SyncLink, _ server: Server) {
            client = SyncClient(link: link) { try await server.answer($0) }
        }

        var texts: [String] { records.values.map(\.text).sorted() }
        var local: SyncLocal { SyncLocal(records: Array(records.values), removed: removed) }

        func say(_ text: String, id: String = UUID().uuidString) { put(SyncRecord(kind: .dictation, id: id, date: .now, text: text)) }
        func put(_ record: SyncRecord) { records[record.key] = record }
        func delete(_ key: String) { records[key] = nil; removed.insert(key) }
        /// Gone without the user's doing.
        func lose() { records = [:] }

        private func apply(_ incoming: [SyncRecord]) {
            for record in incoming { records[record.key] = record.isRemoved ? nil : record }
        }

        func sync() async throws {
            try await engine.run(client: client, local: { await self.local }, apply: { await self.apply($0) })
        }
    }

    private static func link() throws -> SyncLink { try SyncLink(address: "sync.example.com", accessCode: "kod") }

    @Test func bothDevicesEndWithTheSameWords() async throws {
        let (server, link) = (Server(), try Self.link())
        let (mac, phone) = (Device(link, server), Device(link, server))
        for number in 1...5 { await mac.say("z Maca \(number)") }
        await phone.say("z telefonu")
        try await mac.sync()
        try await phone.sync()
        try await mac.sync()
        #expect(await mac.texts.count == 6)
        #expect(await mac.texts == phone.texts)
    }

    @Test func theServerSeesNoText() async throws {
        let (server, link) = (Server(), try Self.link())
        let mac = Device(link, server)
        await mac.say("tajne hasło", id: "ABC")
        try await mac.sync()
        for item in await server.items.values {
            #expect(item.data.range(of: Data("tajne".utf8)) == nil)
            #expect(item.data.range(of: Data("ABC".utf8)) == nil)
            #expect(item.id.count == 64 && !item.id.contains("ABC"))
        }
    }

    @Test func aDeletedDictationDisappearsEverywhereButALostStoreDeletesNothing() async throws {
        let (server, link) = (Server(), try Self.link())
        let (mac, phone) = (Device(link, server), Device(link, server))
        await mac.say("jeden", id: "1")
        await mac.say("dwa", id: "2")
        try await mac.sync()
        try await phone.sync()
        await phone.delete("dictation:1")
        try await phone.sync()
        try await mac.sync()
        #expect(await mac.texts == ["dwa"])
        await mac.lose()
        try await mac.sync()
        try await phone.sync()
        #expect(await phone.texts == ["dwa"])
    }

    @Test func aWordNoLongerLearnedIsRemovedAndCanComeBack() async throws {
        let (server, link) = (Server(), try Self.link())
        let (mac, phone) = (Device(link, server), Device(link, server))
        let word = LearningWord(key: "pl:istotny", text: "istotny", insteadOf: "ważny", addedAt: .now)
        let record = SyncRecord(kind: .learning, id: word.key, date: word.addedAt, learning: word)
        await mac.put(record)
        try await mac.sync()
        try await phone.sync()
        #expect(await phone.records.values.map(\.learning) == [word])
        await phone.lose()
        try await phone.sync()
        try await mac.sync()
        #expect(await mac.records.isEmpty)
        await mac.put(record)
        try await mac.sync()
        try await phone.sync()
        #expect(await phone.records.count == 1)
    }

    @Test func aNewServerDatabaseGetsEverythingAgain() async throws {
        let (server, link) = (Server(), try Self.link())
        let mac = Device(link, server)
        await mac.say("jeden")
        try await mac.sync()
        await server.reset()
        try await mac.sync()
        #expect(await server.items.count == 1)
        #expect(await mac.texts == ["jeden"])
    }

    @Test func anotherKeyIsRefused() async throws {
        let server = Server()
        let mac = Device(try Self.link(), server)
        await mac.say("jeden")
        try await mac.sync()
        let stranger = Device(try Self.link(), server)
        await #expect(throws: SyncError.wrongKey) { try await stranger.sync() }
    }

    @Test func aRecordMovedToAnotherIdIsRefused() throws {
        let cipher = SyncCipher(key: try Self.link().key)
        var item = try cipher.seal(SyncRecord(kind: .dictation, id: "1", date: .now, text: "a"))
        item.id = try cipher.seal(SyncRecord(kind: .dictation, id: "2", date: .now, text: "b")).id
        #expect(throws: SyncError.wrongKey) { try cipher.open(item) }
    }

    @Test func theCodeConnectsTheNextDevice() throws {
        let link = try SyncLink(address: " Sync.Example.com/slowa/ ", accessCode: "a+b/c=&d ")
        #expect(link.server.absoluteString == "https://sync.example.com/slowa")
        #expect(try SyncLink(text: link.text) == link)
        #expect(throws: SyncError.badAddress) { try SyncLink(address: "http://sync.example.com", accessCode: "a") }
        #expect(throws: SyncError.unauthorized) { try SyncLink(address: "sync.example.com", accessCode: "a b") }
        for text in ["captylo://keyboard/start", "captylo://sync?server=https://sync.example.com&code=a&key=YQ==", ""] {
            #expect(throws: SyncError.badCode) { try SyncLink(text: text) }
        }
    }

    @MainActor
    @Test func theQRCodeHoldsTheLink() throws {
        let link = try SyncLink(address: "sync.example.com/slowa", accessCode: "a+b/c=&d")
        let drawn = try #require(WordSyncPanel.qrCode(link.text))
        let size = NSSize(width: 380, height: 380)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSGraphicsContext.current?.imageInterpolation = .none
            drawn.draw(in: rect.insetBy(dx: 16, dy: 16))
            return true
        }
        let picture = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let codes = detector.features(in: CIImage(cgImage: picture)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(codes == [link.text])
    }

    // MARK: WordSync

    /// What a test decides about the Keychain, the network and the words said here.
    private actor World {
        var saved: String?
        var records: [SyncRecord] = []
        var loads = 0
        var sends = 0
        var holdsLoads = false
        var holdsSends = false

        func save(_ text: String) { saved = text }
        func say(_ text: String) { records.append(SyncRecord(kind: .dictation, id: UUID().uuidString, date: .now, text: text)) }
        func hold(loads: Bool = false, sends: Bool = false) { (holdsLoads, holdsSends) = (loads, sends) }

        func load() async -> String? {
            loads += 1
            let link = saved
            while holdsLoads { try? await Task.sleep(for: .milliseconds(5)) }
            return link
        }

        func remove() async {
            saved = nil
            // The Keychain answers a waiting read while the item goes away.
            holdsLoads = false
            try? await Task.sleep(for: .milliseconds(100))
        }

        func passSend() async throws {
            sends += 1
            while holdsSends { try await Task.sleep(for: .milliseconds(5)) }
        }
    }

    @MainActor
    private static func wordSync(_ world: World, _ server: Server, fileURL: URL) -> WordSync {
        WordSync(
            fileURL: fileURL,
            secrets: WordSync.Secrets(load: { await world.load() }, save: { await world.save($0) }, remove: { await world.remove() }),
            send: { request in
                try await world.passSend()
                return try await server.answer(request)
            },
            local: { SyncLocal(records: await world.records) },
            apply: { _ in }
        )
    }

    private static func wait(for condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out")
    }

    @MainActor
    @Test(arguments: [true, false])
    func disconnectingDuringASyncLeavesNothing(whileReadingTheKeychain: Bool) async throws {
        let (world, server) = (World(), Server())
        let fileURL = FileManager.default.temporaryDirectory.appending(path: "sync-\(UUID().uuidString)/sync.json")
        let sync = Self.wordSync(world, server, fileURL: fileURL)
        await sync.connect(try Self.link())
        #expect(sync.isConnected)
        await world.say("jeden")
        let (loads, sends) = (await world.loads, await world.sends)
        await world.hold(loads: whileReadingTheKeychain, sends: !whileReadingTheKeychain)
        let running = Task { await sync.sync() }
        try await Self.wait { whileReadingTheKeychain ? await world.loads > loads : await world.sends > sends }
        await sync.disconnect()
        await world.hold()
        await running.value
        #expect(!sync.isConnected && !sync.isSyncing && sync.error == nil)
        #expect(SyncEngine.load(fileURL) == nil)
        #expect(await server.items.isEmpty)
    }

    @MainActor
    @Test func whatIsSaidDuringASyncGoesOutRightAfterIt() async throws {
        let (world, server) = (World(), Server())
        let fileURL = FileManager.default.temporaryDirectory.appending(path: "sync-\(UUID().uuidString)/sync.json")
        let sync = Self.wordSync(world, server, fileURL: fileURL)
        await sync.connect(try Self.link())
        await world.say("jeden")
        let sends = await world.sends
        await world.hold(sends: true)
        let running = Task { await sync.sync() }
        try await Self.wait { await world.sends > sends }
        await world.say("dwa")
        await sync.sync()
        await world.hold()
        await running.value
        #expect(await server.items.count == 2)
        #expect(sync.error == nil)
    }

    @Test func daysCountedApartAddUp() {
        let date = Date(timeIntervalSince1970: 1_798_455_600)
        var (one, two) = (VocabularyDay(date: date), VocabularyDay(date: date))
        var (short, full) = (SpokenWindow(), SpokenWindow())
        one.add(Array(repeating: VocabularyWord(key: "pl:rzecz", isContent: true), count: 50), window: &short)
        two.add((0..<2000).map { VocabularyWord(key: "pl:\($0 % 500)", isContent: true) }, window: &full)
        let merged = VocabularyDay.merged([two, one])
        #expect(merged.count == 1)
        #expect(merged.first?.words == 2050)
        #expect(merged.first?.variation == 0.25)
        #expect(merged.first?.counts["pl:rzecz"] == 50)
    }
}
