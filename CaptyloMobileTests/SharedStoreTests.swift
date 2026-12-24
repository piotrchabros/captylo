import Foundation
import Testing
@testable import CaptyloMobile

struct SharedStoreTests {
    private func makeStore() -> SharedStore {
        let name = "captylo.tests.\(UUID().uuidString)"
        return SharedStore(defaults: UserDefaults(suiteName: name)!)
    }

    @Test func roundTripsTheState() {
        let store = makeStore()
        #expect(store.readState() == KeyboardState())
        let state = KeyboardState(phase: .done, takeID: 3, text: "Cześć", finishedAt: Date(timeIntervalSince1970: 100))
        store.writeState(state)
        #expect(store.readState() == state)
    }

    @Test func heartbeatDecidesWhetherTheSessionIsAlive() {
        let store = makeStore()
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(!store.isSessionAlive(now: now))
        store.heartbeat = now.addingTimeInterval(-2)
        #expect(store.isSessionAlive(now: now))
        store.heartbeat = now.addingTimeInterval(-10)
        #expect(!store.isSessionAlive(now: now))
        store.heartbeat = nil
        #expect(!store.isSessionAlive(now: now))
    }

    @Test func keepsTheLanguageModeAndTheConsumedTake() {
        let store = makeStore()
        #expect(store.languageMode == .auto)
        store.languageMode = .english
        #expect(store.languageMode == .english)
        store.consumedTakeID = 7
        #expect(store.consumedTakeID == 7)
    }

    @Test func commandsRoundTripThroughTheirNotificationNames() {
        for command in SessionCommand.allCases {
            #expect(SessionCommand(notificationName: command.notificationName) == command)
        }
        #expect(SessionCommand(notificationName: SharedSession.stateChanged) == nil)
    }

    @Test func recognizesOnlyTheStartURL() {
        #expect(SharedSession.isStartURL(SharedSession.startURL))
        #expect(!SharedSession.isStartURL(URL(string: "captylo://pro/done")!))
        #expect(!SharedSession.isStartURL(URL(string: "https://keyboard/start")!))
    }
}
