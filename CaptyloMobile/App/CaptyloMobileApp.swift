import SwiftUI

/// The Captylo app on iOS: the speech model and the dictation session behind the Captylo keyboard.
@main
struct CaptyloMobileApp: App {
    @State private var model: SpeechModel
    @State private var session: DictationSession
    /// Set when the keyboard opened the app to start a session: the screen then asks the user
    /// to go back to where they were typing.
    @State private var openedFromKeyboard = false

    init() {
        let model = SpeechModel()
        _model = State(initialValue: model)
        _session = State(initialValue: DictationSession(model: model, store: SharedStore.appGroup()))
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                HomeView(model: model, session: session, openedFromKeyboard: $openedFromKeyboard)
                    .navigationTitle("Captylo")
            }
            .onOpenURL { url in
                guard SharedSession.isStartURL(url) else { return }
                openedFromKeyboard = true
                Task {
                    await session.start()
                }
            }
            .task {
                model.loadIfInstalled()
            }
        }
    }
}
