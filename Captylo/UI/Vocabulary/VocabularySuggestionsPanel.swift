import SwiftUI

/// Words used often, each with ones the user does not use yet; a click starts learning one.
@MainActor
struct VocabularySuggestionsPanel: View {
    let suggestions: [VocabularyReport.Suggestion]
    let store: VocabularyStore

    var body: some View {
        GlassPanel(spacing: 14) {
            GlassSectionHeader("Spróbuj zamiast", systemImage: "arrow.triangle.swap")
            ForEach(suggestions) { suggestion in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(verbatim: suggestion.word.word)
                            .font(GlassFont.bodyMedium)
                            .foregroundStyle(GlassColor.textPrimary)
                        Text(verbatim: "\(suggestion.word.count)×")
                            .font(GlassFont.caption)
                            .foregroundStyle(GlassColor.textSecondary)
                        Spacer(minLength: 8)
                        Button("Nie proponuj") { store.hide(suggestion.word.key) }
                            .buttonStyle(.plain)
                            .font(GlassFont.caption)
                            .foregroundStyle(GlassColor.textSecondary)
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(suggestion.alternatives) { alternative in
                            Button {
                                store.learn(alternative, insteadOf: suggestion.word.word)
                            } label: {
                                Label { Text(verbatim: alternative.text) } icon: { Image(systemName: alternative.isRare ? "book" : "plus") }
                            }
                            .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Słowa, których jeszcze nie używasz. Kliknij jedno, żeby się go uczyć. Nie każde pasuje do każdego zdania.")
                if suggestions.contains(where: { $0.alternatives.contains(where: \.isRare) }) {
                    Text("Książka oznacza słowo rzadsze, znane z książek i prac naukowych. Takie słowa trafią na początek, gdy opanujesz popularne.")
                }
            }
                .font(GlassFont.caption)
                .foregroundStyle(GlassColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
