import SwiftUI

/// The words the user picked, with their uses since.
@MainActor
struct VocabularyLearningPanel: View {
    let learning: [VocabularyReport.Learning]
    let store: VocabularyStore

    var body: some View {
        GlassPanel(spacing: 12) {
            GlassSectionHeader("Uczysz się", systemImage: "graduationcap")
            ForEach(learning) { item in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.word.text)
                            .font(GlassFont.bodyMedium)
                            .foregroundStyle(GlassColor.textPrimary)
                        Text("zamiast „\(item.word.insteadOf)”")
                            .font(GlassFont.caption)
                            .foregroundStyle(GlassColor.textSecondary)
                    }
                    Spacer(minLength: 8)
                    if item.isLearned {
                        GlassBadge("Opanowane", systemImage: "checkmark", tone: .success)
                    } else {
                        GlassBadge(title: Text(verbatim: "\(item.uses)/\(LearningWord.goal)"))
                    }
                    Button {
                        store.stopLearning(item.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(GlassColor.textSecondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(Text("Usuń \(item.word.text)"))
                    .accessibilityLabel(Text("Usuń \(item.word.text)"))
                }
            }
            Text("Użyj słowa 3 razy w dyktowaniu, a będzie opanowane.")
                .font(GlassFont.caption)
                .foregroundStyle(GlassColor.textSecondary)
        }
    }
}
