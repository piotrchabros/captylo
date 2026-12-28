import Foundation
import Testing
@testable import Captylo

struct VocabularyTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }()
    private static let now = Date(timeIntervalSince1970: 1_798_455_600)

    private static func day(_ ago: Int, _ words: [String]) -> VocabularyDay {
        var window = SpokenWindow()
        return day(ago, words, &window)
    }

    private static func day(_ ago: Int, _ words: [String], _ window: inout SpokenWindow) -> VocabularyDay {
        let start = calendar.startOfDay(for: now)
        var day = VocabularyDay(date: calendar.date(byAdding: .day, value: -ago, to: start)!)
        day.add(words.map { VocabularyWord(key: $0, isContent: true) }, window: &window)
        return day
    }

    private static func unique(_ count: Int) -> [String] {
        (0..<count).map { "pl:u\($0)" }
    }

    // MARK: Words

    @Test func formsOfOneWordCountAsOne() throws {
        let analyzer = try #require(VocabularyAnalyzer.bundled())
        let words = analyzer.words(in: "Robię to, co robiłem i robiłbym. Ważnego klienta, ważny klient!")
        #expect(words.filter { $0.key == "pl:robić" }.count == 3)
        #expect(words.filter { $0.key == "pl:ważny" }.count == 2)
        #expect(words.filter(\.isContent).map(\.key) == ["pl:robić", "pl:robić", "pl:robić", "pl:ważny", "pl:klient", "pl:ważny", "pl:klient"])
    }

    @Test func eachTakeHasItsLanguage() throws {
        let analyzer = try #require(VocabularyAnalyzer.bundled())
        let words = analyzer.words(in: "I don’t think she's making the best decisions to do it")
        #expect(words.map(\.key) == ["en:i", "en:do", "en:think", "en:she", "en:make", "en:the", "en:good", "en:decision", "en:to", "en:do", "en:it"])
        #expect(words.filter(\.isContent).map(\.key) == ["en:think", "en:make", "en:good", "en:decision"])
        #expect(analyzer.words(in: "Idę do domu, a to jest daleko").allSatisfy { $0.key.hasPrefix("pl:") })
    }

    @Test func numbersAreSkippedAndNamesAreNeverShown() throws {
        let analyzer = try #require(VocabularyAnalyzer.bundled())
        let words = analyzer.words(in: "Zapłaciłem 250 zł za Xyzzbud i deploymencik w 2026")
        #expect(!words.contains { $0.key.contains("2") })
        #expect(words.first { $0.key == "pl:xyzzbud" }?.isContent == false)
        #expect(words.first { $0.key == "pl:deploymencik" }?.isContent == true)
        #expect(analyzer.words(in: "").isEmpty)
    }

    @Test func everySynonymCanBeCounted() throws {
        let analyzer = try #require(VocabularyAnalyzer.bundled())
        for language in ["pl", "en"] {
            let url = try #require(Bundle.main.url(forResource: "synonyms-\(language)", withExtension: "txt"))
            let table = language == "pl" ? analyzer.polish : analyzer.english
            for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
                let head = String(try #require(line.split(separator: ":").first))
                #expect(table.entry(for: head) == LemmaTable.Entry(lemma: head, isFunction: false), "\(head)")
                let alternatives = analyzer.synonyms[VocabularyWord.key(head, language)]
                #expect(alternatives.count >= 3, "\(head)")
                #expect(alternatives.filter { !$0.isRare }.count >= 2, "\(head)")
                for alternative in alternatives {
                    let word = VocabularyWord.lemma(alternative.key)
                    #expect(table.entry(for: word)?.lemma == word, "\(head): \(word)")
                }
            }
        }
    }

    // MARK: Variation

    @Test func variationIsTheShareOfDifferentWordsAmongTheLast2000() {
        #expect(Self.day(0, Self.unique(1999)).variation == nil)
        #expect(Self.day(0, Self.unique(2000)).variation == 1)
        #expect(Self.day(0, Self.unique(5000)).variation == 1)
        #expect(Self.day(0, Array(repeating: "pl:a", count: 2500)).variation == 0.0005)
        #expect(Self.day(0, Self.unique(1000) + Self.unique(1000)).variation == 0.5)
        // Only the last 2000 count.
        #expect(Self.day(0, Self.unique(2000) + Array(repeating: "pl:a", count: 2000)).variation == 0.0005)
    }

    @Test func theWindowGoesOnAcrossDays() {
        var window = SpokenWindow()
        #expect(Self.day(2, Self.unique(1500), &window).variation == nil)
        #expect(Self.day(1, Array(repeating: "pl:a", count: 500), &window).variation == 0.7505)
        #expect(Self.day(0, Array(repeating: "pl:a", count: 500), &window).variation == 0.5005)
        #expect(SpokenWindow(keys: Array(window.keys)).different == window.different)
    }

    @Test func takesOfOneDayContinueEachOther() {
        let words = (0..<200).map { "pl:w\($0 * $0 % 37)" }
        var window = SpokenWindow()
        var split = Self.day(0, Array(words.prefix(30)), &window)
        split.add(words.dropFirst(30).map { VocabularyWord(key: $0, isContent: true) }, window: &window)
        #expect(split == Self.day(0, words))
    }

    @Test func theTopWordCameBackAtLeastOnce() {
        #expect(Self.day(0, ["pl:a", "pl:b"]).top == nil)
        let top = Self.day(0, ["pl:b", "pl:a", "pl:b", "pl:a", "pl:c"]).top
        #expect(top?.key == "pl:a")
        #expect(top?.count == 2)
    }

    // MARK: Report

    private static func report(_ days: [VocabularyDay], range: Int = 7, learning: [LearningWord] = [], hidden: Set<String> = []) -> VocabularyReport {
        var synonyms = Synonyms()
        synonyms.add("ważny: istotny, kluczowy\npróbować: starać się\n", language: "pl")
        return VocabularyReport(days: days, range: range, learning: learning, hidden: hidden, synonyms: synonyms, now: now, calendar: calendar)
    }

    @Test func reportShowsTheLast2000WordsAndComparesWithTheStateBeforeItsRange() {
        var window = SpokenWindow()
        let days = [
            Self.day(20, Self.unique(100), &window),
            Self.day(7, Self.unique(1000) + Self.unique(1000), &window),
            Self.day(3, ["pl:u1", "pl:u2"], &window),
            Self.day(1, Self.unique(2000), &window),
        ]
        let report = Self.report(days)
        #expect(report.points.map(\.variation) == [0.5, 1])
        #expect(report.words == 2002)
        #expect(report.variation == 1)
        #expect(report.change == 0.5)
        #expect(Self.report([]).variation == nil)
    }

    @Test func reportSaysHowManyWordsThereAreUntilItCanMeasure() {
        var window = SpokenWindow()
        let report = Self.report([Self.day(20, Self.unique(100), &window), Self.day(1, Self.unique(40), &window)])
        #expect(report.variation == nil)
        #expect(report.points.isEmpty)
        #expect(report.measuredWords == 140)
        #expect(report.progressText.contains("140"))
    }

    @Test func differentWordsAreCountedPerDayAndOnceInTheWholeRange() {
        let report = Self.report([
            Self.day(20, ["pl:dawny"]),
            Self.day(6, ["pl:a", "pl:b", "pl:a"]),
            Self.day(0, ["pl:b", "pl:c", "pl:d"]),
        ])
        #expect(report.dailyDifferent.map(\.count) == [2, 0, 0, 0, 0, 0, 3])
        #expect(report.different == 4)
        #expect(Self.report([], range: 90).dailyDifferent.count == 90)
    }

    @Test func suggestsOnlyWordsNotUsedPickedOrHidden() {
        let days = [Self.day(1, ["pl:ważny", "pl:ważny", "pl:ważny", "pl:istotny", "pl:próbować", "pl:próbować"])]
        #expect(Self.report(days).suggestions.map(\.id) == ["pl:ważny"])
        #expect(Self.report(days).suggestions.first?.alternatives.map(\.text) == ["kluczowy"])
        #expect(Self.report(days, hidden: ["pl:ważny"]).suggestions.isEmpty)
        let picked = LearningWord(key: "pl:kluczowy", text: "kluczowy", insteadOf: "ważny", addedAt: Self.now)
        #expect(Self.report(days, learning: [picked]).suggestions.isEmpty)
    }

    @Test func popularWordsComeFirstAndRareOnesOnceThoseAreLearned() {
        var synonyms = Synonyms()
        synonyms.add("ważny: istotny, kluczowy, znaczący | doniosły, newralgiczny", language: "pl")
        func variants(_ used: [String], daysAgo: Int = 0) -> [String]? {
            let days = [Self.day(0, Array(repeating: "pl:ważny", count: 3)), Self.day(daysAgo, used)]
            let report = VocabularyReport(days: days, range: 7, synonyms: synonyms, now: Self.now, calendar: Self.calendar)
            return report.suggestions.first?.alternatives.map(\.text)
        }
        let istotny = Array(repeating: "pl:istotny", count: 3)
        let kluczowy = Array(repeating: "pl:kluczowy", count: 3)
        #expect(variants([]) == ["istotny", "kluczowy", "znaczący", "doniosły"])
        #expect(variants(istotny) == ["kluczowy", "znaczący", "doniosły", "newralgiczny"])
        #expect(variants(istotny + kluczowy) == ["doniosły", "newralgiczny", "znaczący"])
        // Learned before the range: still known, and offered again only after the rare ones.
        #expect(variants(istotny + kluczowy, daysAgo: 20) == ["doniosły", "newralgiczny", "istotny", "kluczowy"])
    }

    @Test func aLearnedWordIsCountedSinceItWasPicked() {
        let picked = LearningWord(key: "pl:starać", text: "starać się", insteadOf: "próbować", addedAt: Self.now.addingTimeInterval(-2 * 86_400))
        let uses = Array(repeating: "pl:starać", count: 2)
        let report = Self.report([Self.day(5, uses), Self.day(1, uses)], learning: [picked])
        #expect(report.learning.map(\.uses) == [2])
        #expect(report.learning.first?.isLearned == false)
        #expect(Self.report([Self.day(1, uses), Self.day(0, uses)], learning: [picked]).learning.first?.isLearned == true)
    }

    // MARK: Storage

    @MainActor
    @Test func storeKeepsCountsAndGoesOnWithTheWindow() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "vocabulary-\(UUID().uuidString)/vocabulary.json")
        let store = VocabularyStore(fileURL: url)
        let word = VocabularyWord(key: "pl:ważny", isContent: true)
        store.record([word], at: Self.now.addingTimeInterval(-86_400), calendar: Self.calendar)
        store.record([word], at: Self.now, calendar: Self.calendar)
        store.record([word], at: Self.now, calendar: Self.calendar)
        store.learn(Synonyms.Alternative(text: "istotny", key: "pl:istotny"), insteadOf: "ważny", now: Self.now)
        store.hide("pl:rzecz")

        let reopened = VocabularyStore(fileURL: url)
        #expect(reopened.days.map(\.counts) == [["pl:ważny": 1], ["pl:ważny": 2]])
        #expect(reopened.days.map(\.windowWords) == [1, 3])
        #expect(reopened.learning.map(\.key) == ["pl:istotny"])
        #expect(reopened.hidden == ["pl:rzecz"])
        reopened.stopLearning("pl:istotny")
        reopened.deleteDays()
        #expect(VocabularyStore(fileURL: url).days.isEmpty)
        #expect(VocabularyStore(fileURL: url).learning.isEmpty)
        // The window is deleted too.
        reopened.record([word], at: Self.now, calendar: Self.calendar)
        #expect(VocabularyStore(fileURL: url).days.map(\.windowWords) == [1])
    }

    @MainActor
    @Test func aFileFromBeforeTheWindowStillOpens() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "vocabulary-\(UUID().uuidString)/vocabulary.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let store = VocabularyStore(fileURL: url)
        store.record([VocabularyWord(key: "pl:ważny", isContent: true)], at: Self.now, calendar: Self.calendar)
        var file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var days = try #require(file["days"] as? [[String: Any]])
        file["recent"] = nil
        days[0]["windowWords"] = nil
        days[0]["windowDifferent"] = nil
        days[0].merge(["windowSum": 12.5, "windows": 20, "tail": ["pl:ważny"]]) { $1 }
        file["days"] = days
        try JSONSerialization.data(withJSONObject: file).write(to: url)
        let reopened = VocabularyStore(fileURL: url)
        #expect(reopened.days.map(\.counts) == [["pl:ważny": 1]])
        #expect(reopened.days.first?.variation == nil)
    }

    @Test func theMacCountsOnlyWhatTheUserDictated() async throws {
        let database = Database(modelContainer: try Store.makeInMemoryContainer())
        try await database.save(DictationRecord(createdAt: Self.now, text: "co mówię", enhancedText: "wersja AI", status: .completed))
        try await database.save(DictationRecord(createdAt: Self.now, text: "cudzy plik", status: .completed, source: .file))
        try await database.save(DictationRecord(createdAt: Self.now, text: "", status: .failed))
        try await database.save(DictationRecord(createdAt: Self.now.addingTimeInterval(-86_400), text: "za stare", status: .completed))
        let texts = try await database.spokenTexts(since: Self.now.addingTimeInterval(-3600))
        #expect(texts.map(\.text) == ["co mówię"])
    }

    @MainActor
    @Test func thePreviewShowsSuggestionsAndARisingLine() throws {
        let analyzer = try #require(VocabularyAnalyzer.bundled())
        let texts = DesignPreviewData.sampleSpokenTexts(now: Self.now, calendar: Self.calendar)
        let days = VocabularyDay.days(of: texts, analyzer: analyzer, calendar: Self.calendar)
        let report = VocabularyReport(days: days, range: 30, synonyms: analyzer.synonyms, now: Self.now, calendar: Self.calendar)
        #expect(report.points.count == 30)
        #expect(!report.suggestions.isEmpty)
        #expect((report.points.last?.variation ?? 0) > (report.points.first?.variation ?? 1))
    }
}
