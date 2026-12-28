import SwiftUI

/// "Bogactwo słów": how varied the dictated words are from day to day, the ones used most and what
/// could replace them. Counted from the history and the connected conversations each time the page
/// opens, a dictation lands or a conversation is read.
@MainActor
struct VocabularyView: View {
    @Environment(AppState.self) private var appState
    @AppStorage("vocabulary.range") private var range = 30
    @State private var days: [VocabularyDay] = []
    @State private var synonyms = Synonyms()
    @State private var loadState = LoadState.loading

    private enum LoadState {
        case loading
        case ready
        case failed
    }

    var body: some View {
        let store = appState.vocabulary
        let advised = appState.conversations.store.conversations.filter { !($0.tips ?? []).isEmpty }
        let report = VocabularyReport(
            days: days, range: range, learning: store.learning, hidden: store.hidden,
            synonyms: synonyms, now: .now, calendar: .current
        )
        MainGlassPage(spacing: 18) {
            VocabularyVariationPanel(report: report, range: $range, message: message(report))
            if report.different > 0 {
                DifferentWordsPanel(report: report, range: range)
            }
            if !advised.isEmpty {
                SpeechTipsPanel(conversations: advised)
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 18) {
                    if !report.suggestions.isEmpty {
                        VocabularySuggestionsPanel(suggestions: report.suggestions, store: store)
                    }
                    if !report.learning.isEmpty {
                        VocabularyLearningPanel(learning: report.learning, store: store)
                    }
                }
                if !report.topWords.isEmpty {
                    VocabularyTopWordsPanel(words: report.topWords)
                        .frame(width: 250)
                }
            }
            ConversationSourcesPanel(sync: appState.conversations)
            WordSyncPanel(sync: appState.wordSync, isHistorySaved: appState.settings.saveHistory)
        }
        .task(id: [appState.statsVersion, appState.conversations.store.conversations.count]) {
            await reload()
        }
    }

    /// Shown in place of the chart.
    private func message(_ report: VocabularyReport) -> String? {
        switch loadState {
        case .loading: return days.isEmpty ? String(localized: "Liczę słowa…") : nil
        case .failed: return String(localized: "Nie udało się policzyć słów.")
        case .ready:
            guard report.variation == nil else { return nil }
            return appState.settings.saveHistory
                ? report.progressText
                : String(localized: "Bogactwo słów liczy się z historii, a jej zapisywanie jest wyłączone. Włącz „Zapisuj historię” w Ustawieniach.")
        }
    }

    private func reload() async {
        let calendar = Calendar.current
        // The longest range and the one before it, or longer for a word learned since.
        let longest = 2 * (VocabularyReport.ranges.max() ?? 90)
        let oldest = calendar.date(byAdding: .day, value: -longest, to: .now) ?? .now
        let since = calendar.startOfDay(for: min(oldest, appState.vocabulary.learning.map(\.addedAt).min() ?? oldest))
        do {
            let texts = appState.isDesignPreview
                ? DesignPreviewData.sampleSpokenTexts(now: .now)
                : try await appState.database.spokenTexts(since: since)
                    + appState.conversations.store.conversations.filter { $0.date >= since && !$0.text.isEmpty }.map { ($0.date, $0.text) }
            let counted = await Task.detached(priority: .userInitiated) { () -> ([VocabularyDay], Synonyms)? in
                guard let analyzer = VocabularyAnalyzer.bundled() else { return nil }
                return (VocabularyDay.days(of: texts, analyzer: analyzer, calendar: calendar), analyzer.synonyms)
            }.value
            guard !Task.isCancelled else { return }
            guard let counted else {
                loadState = .failed
                return
            }
            (days, synonyms) = counted
            loadState = .ready
        } catch {
            Log.data.error("Vocabulary load failed: \(error.localizedDescription, privacy: .public)")
            loadState = .failed
        }
    }
}
