import SwiftUI

/// "Bogactwo słów": how varied the dictated words are from day to day, the ones used most and what
/// could replace them. Counted on the phone (`SharedWords`).
@MainActor
struct VocabularyScreen: View {
    let words: SharedWords
    let synonyms: Synonyms

    @AppStorage("vocabulary.range") private var range = 30
    @State private var isOn = SharedStore.appGroup().isVocabularyOn
    @State private var confirmsDelete = false

    private static let chartStyle = VocabularyChart.Style(
        line: .teal, grid: .secondary.opacity(0.3), label: .secondary, text: .primary,
        labelFont: .caption2, detailFont: .footnote
    )

    private var store: VocabularyStore { words.vocabulary }

    var body: some View {
        let report = VocabularyReport(
            days: words.days, range: range, learning: store.learning, hidden: store.hidden,
            synonyms: synonyms, now: .now, calendar: .current
        )
        Form {
            variation(report)
            if report.different > 0 {
                differentWords(report)
            }
            if !report.suggestions.isEmpty {
                suggestions(report)
            }
            if !report.learning.isEmpty {
                learning(report)
            }
            if !report.topWords.isEmpty {
                Section("Najczęstsze słowa") {
                    ForEach(report.topWords) { word in
                        LabeledContent {
                            Text(verbatim: "\(word.count)×")
                        } label: {
                            Text(verbatim: word.word)
                        }
                    }
                }
            }
            WordSyncSection(words: words)
            settings
        }
        .task(id: [words.sync.version, words.takes]) { await words.count() }
        .navigationTitle("Bogactwo słów")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func variation(_ report: VocabularyReport) -> some View {
        Section {
            Picker("Zakres", selection: $range) {
                ForEach(VocabularyReport.ranges, id: \.self) { days in
                    Text("\(days) dni").tag(days)
                }
            }
            .pickerStyle(.segmented)
            if let variation = report.variation {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: VocabularyReport.percent(variation))
                        .font(.largeTitle.bold().monospacedDigit())
                    Spacer()
                    if let change = report.change {
                        VStack(alignment: .trailing) {
                            Text(verbatim: VocabularyReport.changeText(change))
                                .font(.callout.monospacedDigit())
                            Text("wobec stanu sprzed \(range) dni")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                VocabularyChart(report: report, range: range, showsWords: false, style: Self.chartStyle)
                    .frame(height: 220)
            } else {
                Text(verbatim: report.progressText)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Wariacja")
        } footer: {
            Text("Ile z ostatnich 2000 podyktowanych słów jest różnych. Odmiany jednego słowa liczą się jako to samo słowo. 100% znaczy, że nic się nie powtarza: to kierunek, nie wynik do osiągnięcia.")
        }
    }

    private func differentWords(_ report: VocabularyReport) -> some View {
        Section {
            VStack(alignment: .leading) {
                Text(verbatim: VocabularyReport.number(report.different))
                    .font(.largeTitle.bold().monospacedDigit())
                Text("różnych słów łącznie w ostatnich \(range) dniach")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            DifferentWordsChart(report: report, range: range, style: Self.chartStyle)
                .frame(height: 200)
        } header: {
            Text("Różne słowa")
        } footer: {
            Text("Słupek pokazuje, ile różnych słów padło danego dnia. W sumie za cały okres każde słowo liczy się raz, choćby wracało codziennie. Nazwy własne i słowa takie jak „i” czy „w” są pominięte.")
        }
    }

    private func suggestions(_ report: VocabularyReport) -> some View {
        Section {
            ForEach(report.suggestions) { suggestion in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(verbatim: suggestion.word.word).font(.headline)
                        Text(verbatim: "\(suggestion.word.count)×").foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(suggestion.alternatives) { alternative in
                                Button {
                                    store.learn(alternative, insteadOf: suggestion.word.word)
                                } label: {
                                    Label { Text(verbatim: alternative.text) } icon: { Image(systemName: alternative.isRare ? "book" : "plus") }
                                }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                .swipeActions {
                    Button("Nie proponuj") { store.hide(suggestion.word.key) }
                }
            }
        } header: {
            Text("Spróbuj zamiast")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Słowa, których jeszcze nie używasz. Stuknij jedno, żeby się go uczyć. Nie każde pasuje do każdego zdania.")
                if report.suggestions.contains(where: { $0.alternatives.contains(where: \.isRare) }) {
                    Text("Książka oznacza słowo rzadsze, znane z książek i prac naukowych. Takie słowa trafią na początek, gdy opanujesz popularne.")
                }
            }
        }
    }

    private func learning(_ report: VocabularyReport) -> some View {
        Section {
            ForEach(report.learning) { item in
                LabeledContent {
                    if item.isLearned {
                        // Not a Label: in a form row it leaves an empty area under the text.
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                            Text("Opanowane")
                        }
                        .foregroundStyle(.green)
                    } else {
                        Text(verbatim: "\(item.uses)/\(LearningWord.goal)").monospacedDigit()
                    }
                } label: {
                    Text(verbatim: item.word.text)
                    Text("zamiast „\(item.word.insteadOf)”")
                }
            }
            .onDelete { offsets in
                for key in offsets.map({ report.learning[$0].id }) {
                    store.stopLearning(key)
                }
            }
        } header: {
            Text("Uczysz się")
        } footer: {
            Text("Użyj słowa 3 razy w dyktowaniu, a będzie opanowane.")
        }
    }

    private var settings: some View {
        Section {
            Toggle("Licz słowa z dyktowania", isOn: $isOn)
                .onChange(of: isOn) { _, isOn in
                    SharedStore.appGroup().isVocabularyOn = isOn
                }
            if !words.days.isEmpty {
                Button("Usuń zebrane dane", role: .destructive) { confirmsDelete = true }
                    .confirmationDialog("Usunąć policzone słowa ze wszystkich dni?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                        Button("Usuń", role: .destructive) { Task { await words.deleteOwn() } }
                    } message: {
                        if words.sync.isConnected {
                            Text("Znikną teksty podyktowane na tym iPhonie, także z serwera i z Historii na Macu. Teksty z Maca zostaną.")
                        }
                    }
            }
        } footer: {
            Text("Captylo liczy tylko słowa podyktowane, nie wpisane. Bez połączenia zapisuje na tym iPhonie tylko, ile razy padło każde słowo, a także 2000 ostatnich słów w formie podstawowej.")
        }
    }
}
