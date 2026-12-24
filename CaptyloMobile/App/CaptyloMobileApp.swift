import SwiftUI

/// The Captylo app on iOS: the account and the dictation session behind the Captylo keyboard.
@main
struct CaptyloMobileApp: App {
    @State private var account: MobileAccount
    @State private var session: DictationSession
    /// Set when the keyboard opened the app to start a session: the screen then asks the user
    /// to go back to where they were typing.
    @State private var openedFromKeyboard = false

    init() {
        let account = MobileAccount()
        _account = State(initialValue: account)
        _session = State(initialValue: DictationSession(account: account, store: SharedStore.appGroup()))
    }

    var body: some Scene {
        WindowGroup {
            RootView(account: account, session: session, openedFromKeyboard: $openedFromKeyboard)
                .onOpenURL { url in
                    guard SharedSession.isStartURL(url) else { return }
                    openedFromKeyboard = true
                    Task {
                        await session.start()
                    }
                }
                .task {
                    await account.refresh()
                }
        }
    }
}
