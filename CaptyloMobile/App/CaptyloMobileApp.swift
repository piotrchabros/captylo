import SwiftUI

/// The Captylo app on iOS: the speech model and the dictation session behind the Captylo keyboard.
@main
struct CaptyloMobileApp: App {
    @State private var model: SpeechModel
    @State private var session: DictationSession
    @State private var words: SharedWords
    @Environment(\.scenePhase) private var scenePhase
    private let analyzer: VocabularyAnalyzer?
    /// Set when the keyboard opened the app to start a session: the screen then asks the user
    /// to go back to where they were typing.
    @State private var openedFromKeyboard = false
    /// The code of the Mac, waiting for the user's yes: any app or page could open such a link.
    @State private var offeredLink: SyncLink?

    init() {
        let model = SpeechModel()
        _model = State(initialValue: model)
        // The app's own folder, not the App Group: the keyboard has no use for it.
        let analyzer = VocabularyAnalyzer.bundled()
        self.analyzer = analyzer
        let words = SharedWords(folder: .applicationSupportDirectory, analyzer: analyzer)
        _words = State(initialValue: words)
        let store = SharedStore.appGroup()
        _session = State(initialValue: DictationSession(model: model, store: store) { text in
            guard store.isVocabularyOn else { return }
            Task { await words.record(text) }
        })
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                HomeView(model: model, session: session, words: words, analyzer: analyzer, openedFromKeyboard: $openedFromKeyboard)
                    .navigationTitle("Captylo")
            }
            .alert("Połączyć z tym serwerem?", isPresented: Binding { offeredLink != nil } set: { if !$0 { offeredLink = nil } }, presenting: offeredLink) { link in
                Button("Połącz") { Task { await words.sync.connect(link) } }
                Button("Anuluj", role: .cancel) {}
            } message: { link in
                Text("Captylo będzie wysyłać na \(link.server.host() ?? "") wszystko, co podyktujesz. Połącz tylko, jeśli to kod z Twojego Maca.")
            }
            .onOpenURL { url in
                if let link = try? SyncLink(text: url.absoluteString) {
                    if !words.sync.isConnected { offeredLink = link }
                    return
                }
                guard SharedSession.isStartURL(url) else { return }
                openedFromKeyboard = true
                Task {
                    await session.start()
                }
            }
            .task {
                model.loadIfInstalled()
                words.sync.start()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await words.sync.sync() }
                }
            }
        }
    }
}
