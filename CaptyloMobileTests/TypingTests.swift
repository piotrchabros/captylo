import Foundation
import Testing
@testable import CaptyloMobile

struct TypingTests {
    private let size = CGSize(width: 390, height: 216)
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test(arguments: [KeyPage.letters, .numbers, .symbols], [true, false])
    func rowsFillTheKeyboardWithoutOverlaps(page: KeyPage, globe: Bool) {
        let keys = KeyLayout(page: page, size: size, showsGlobe: globe).keys
        for row in Dictionary(grouping: keys, by: { $0.cell.minY }).values {
            let cells = row.map(\.cell).sorted { $0.minX < $1.minX }
            #expect(cells.first!.minX >= -0.01 && cells.last!.maxX <= size.width + 0.01)
            for (left, right) in zip(cells, cells.dropFirst()) {
                #expect(abs(left.maxX - right.minX) < 0.01)
            }
        }
        #expect(keys.contains { $0.kind == .globe } == globe)
        #expect(keys.contains { $0.kind == .page(.emoji) })
        #expect(keys.contains { $0.kind == .delete } && keys.contains { $0.kind == .newline })
    }

    @Test func everyLetterIsThereAndEveryPolishLetterUnderALongPress() {
        let letters = KeyLayout(page: .letters, size: size, showsGlobe: false).keys.compactMap(\.character)
        #expect(Set(letters) == Set("abcdefghijklmnopqrstuvwxyz".map(String.init)))
        let alternates = Set(letters.flatMap(KeyLayout.alternates))
        #expect(alternates.isSuperset(of: "ąćęłńóśźż".map(String.init)))
    }

    @Test func aTapBesideAKeyFindsTheNearestOne() {
        let layout = KeyLayout(page: .letters, size: size, showsGlobe: false)
        #expect(layout.index(at: CGPoint(x: 1, y: 80)).map { layout.keys[$0].character } == "a")
        #expect(layout.index(at: CGPoint(x: 389, y: 80)).map { layout.keys[$0].character } == "l")
        #expect(layout.index(at: CGPoint(x: 5, y: -5)).map { layout.keys[$0].character } == "q")
    }

    @Test func aLikelyLetterReachesIntoItsNeighbour() throws {
        let layout = KeyLayout(page: .letters, size: size, showsGlobe: false)
        let odds = Dictionary(uniqueKeysWithValues: "abcdefghijklmnopqrstuvwxyz".map { (String($0), $0 == "e" ? 0.9 : 0.004) })
        func letter(_ x: CGFloat, _ y: CGFloat, _ odds: [String: Double]?) -> String? {
            layout.index(at: CGPoint(x: x, y: y), odds: odds).flatMap { layout.keys[$0].character }
        }
        let w = try #require(layout.keys.first { $0.character == "w" }).cell
        #expect(letter(w.maxX - 4, w.midY, nil) == "w")
        #expect(letter(w.maxX - 4, w.midY, odds) == "e")
        // The middle of a key stays that key, however unlikely.
        #expect(letter(w.midX, w.midY, odds) == "w")
        #expect(letter(w.maxX - 11, w.midY, odds) == "w")
        for key in layout.keys where key.character == nil {
            let index = layout.index(at: CGPoint(x: key.cell.midX, y: key.cell.minY + 1), odds: odds)
            #expect(index.map { layout.keys[$0].kind } == key.kind)
        }
    }

    @Test func bubblesStayInsideTheKeyboard() {
        let layout = KeyLayout(page: .letters, size: size, showsGlobe: false)
        for key in layout.keys {
            guard let character = key.character else { continue }
            let count = KeyLayout.alternates(for: character).count + 1
            for frame in KeyLayout.bubble(count: count, over: key.face, in: size.width) {
                #expect(frame.minX >= 0 && frame.maxX <= size.width)
            }
        }
    }

    @Test func shiftTogglesAndADoubleTapLocksIt() {
        var typing = TypingState()
        typing.shiftTapped(now: start)
        #expect(typing.shift == .on)
        typing.shiftTapped(now: start.addingTimeInterval(0.2))
        #expect(typing.shift == .locked)
        typing.textChanged(before: "A", capitalization: .sentences)
        #expect(typing.shift == .locked)
        typing.shiftTapped(now: start.addingTimeInterval(2))
        #expect(typing.shift == .off)
    }

    @Test func sentencesStartWithACapital() {
        for before in [nil, "", "Tak. ", "Co? ", "„Tak.” ", "Linia\n", "  "] as [String?] {
            #expect(TypingState.capitalizes(before, .sentences), "\(before ?? "nil")")
        }
        for before in ["Tak", "Tak ", "Tak, ", "3.", "(nawias) "] {
            #expect(!TypingState.capitalizes(before, .sentences), "\(before)")
        }
        #expect(TypingState.capitalizes("Jan ", .words))
        #expect(!TypingState.capitalizes("", .none))
    }

    @Test func aLateReportKeepsAShiftTappedByHand() {
        var typing = TypingState()
        typing.textChanged(before: "Ala ", inserted: " ", capitalization: .sentences)
        typing.shiftTapped(now: start)
        typing.systemReportedChange(before: "Ala ", capitalization: .sentences)
        #expect(typing.shift == .on)
        typing.systemReportedChange(before: "Ala", capitalization: .sentences)
        #expect(typing.shift == .off)
    }

    @Test func aFieldThatHidesItsTextDoesNotStayInCapitals() {
        var typing = TypingState()
        typing.textChanged(before: nil, capitalization: .sentences)
        #expect(typing.shift == .on)
        typing.textChanged(before: nil, inserted: "A", capitalization: .sentences)
        #expect(typing.shift == .off)
    }

    @Test func onlyTheFirstLetterIsCapital() {
        var typing = TypingState()
        typing.textChanged(before: "", capitalization: .sentences)
        #expect(typing.cased("ż") == "Ż")
        typing.textChanged(before: "Ż", inserted: "Ż", capitalization: .sentences)
        #expect(typing.cased("a") == "a")
    }

    @Test func aDoubleSpaceEndsTheSentence() {
        var typing = TypingState()
        typing.page = .numbers
        // (text before the cursor, seconds, becomes a period)
        let taps: [(String, TimeInterval, Bool)] = [
            ("Tak", 0, false), ("Tak ", 0.3, true), ("Tak. ", 0.5, false), ("Tak.  ", 0.7, false),
            ("Nie", 5, false), ("Nie ", 7, false),
        ]
        for (before, time, expected) in taps {
            let isPeriod = typing.spaceTapped(before: before, now: start.addingTimeInterval(time))
            #expect(isPeriod == expected, "\(before)")
        }
        #expect(typing.page == .letters)
    }
}
