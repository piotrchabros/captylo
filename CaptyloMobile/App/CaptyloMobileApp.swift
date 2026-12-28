import SwiftUI

/// The Captylo app on iOS: the speech model and the dictation session behind the Captylo keyboard.
@main
struct CaptyloMobileApp: App {
    @State private var model: SpeechModel
    @State private var session: DictationSession
    @State private var vocabulary: VocabularyStore
    private let analyzer: VocabularyAnalyzer?
    /// Set when the keyboard opened the app to start a session: the screen then asks the user
    /// to go back to where they were typing.
    @State private var openedFromKeyboard = false

    init() {
        let model = SpeechModel()
        _model = State(initialValue: model)
        // The app's own folder, not the App Group: the keyboard has no use for it.
        let vocabulary = VocabularyStore(fileURL: .applicationSupportDirectory.appending(path: "vocabulary.json"))
        _vocabulary = State(initialValue: vocabulary)
        let analyzer = VocabularyAnalyzer.bundled()
        self.analyzer = analyzer
        let store = SharedStore.appGroup()
        _session = State(initialValue: DictationSession(model: model, store: store) { text in
            guard store.isVocabularyOn, let analyzer else { return }
            vocabulary.record(analyzer.words(in: text))
        })
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                HomeView(model: model, session: session, vocabulary: vocabulary, analyzer: analyzer, openedFromKeyboard: $openedFromKeyboard)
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
