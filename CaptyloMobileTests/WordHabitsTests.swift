import Foundation
import Testing
@testable import CaptyloMobile

struct WordHabitsTests {
    private let now = Date(timeIntervalSince1970: 1_000_000_000)

    private func habits(_ words: [(String, Int)], isKnown: Bool = true) -> WordHabits {
        var habits = WordHabits()
        for (word, count) in words {
            for _ in 0..<count { habits.add(word, isKnown: isKnown, startsSentence: false, now: now) }
        }
        return habits
    }

    @Test func theMostUsedComesFirst() {
        let habits = habits([("projekt", 3), ("proszę", 5), ("prawda", 2), ("kot", 9)])
        #expect(habits.matches("pr", now: now) == ["proszę", "projekt"])
        #expect(habits.matches("prosze", now: now) == ["proszę"])
        #expect(habits.matches("proszę", now: now).isEmpty)
    }

    @Test func aTypingMistakeIsNotAHabit() {
        #expect(habits([("projekt", 1)]).matches("pro", now: now).isEmpty)
        #expect(habits([("projketowy", 2)], isKnown: false).matches("pro", now: now).isEmpty)
        #expect(habits([("Bespokesoft", 3)], isKnown: false).matches("bes", now: now) == ["Bespokesoft"])
    }

    @Test func aTypedPolishLetterCounts() {
        #expect(habits([("sad", 4), ("są", 4), ("sądzę", 2)]).matches("są", now: now) == ["sądzę"])
    }

    @Test func aSentenceStartDoesNotChangeTheSpelling() {
        var habits = WordHabits()
        for _ in 0..<3 { habits.add("Dziękuję", isKnown: true, startsSentence: true, now: now) }
        #expect(habits.matches("dzi", now: now) == ["dziękuję"])
    }

    @Test func oldHabitsFadeAndUndoTakesBack() {
        var habits = habits([("projekt", 4), ("proszę", 2)])
        let day: TimeInterval = 24 * 3_600
        #expect(habits.matches("pr", now: now.addingTimeInterval(80 * day)) == ["projekt", "proszę"])
        #expect(habits.matches("pr", now: now.addingTimeInterval(200 * day)).isEmpty)
        habits.remove("proszę", now: now)
        #expect(habits.matches("pr", now: now) == ["projekt"])
    }

    @Test func aNewHabitOvertakesAnOldOne() {
        var habits = habits([("projekt", 10)])
        let later = now.addingTimeInterval(60 * 24 * 3_600)
        for _ in 0..<3 { habits.add("prezent", isKnown: true, startsSentence: false, now: later) }
        #expect(habits.matches("pr", now: later) == ["prezent", "projekt"])
    }

    @Test func theListStaysSmall() {
        var habits = habits([("ulubione", 5)])
        let letters = Array("abcdefghijklmnoprstuwyz")
        for a in letters { for b in letters { for c in letters.prefix(6) {
            habits.add("x\(a)\(b)\(c)", isKnown: false, startsSentence: false, now: now)
        } } }
        #expect(habits.habits.count <= WordHabits.limit)
        #expect(habits.matches("ulu", now: now) == ["ulubione"])
    }
}
