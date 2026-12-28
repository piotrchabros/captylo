import SwiftUI

/// The words used most in the range, without function words.
@MainActor
struct VocabularyTopWordsPanel: View {
    let words: [VocabularyReport.TopWord]

    var body: some View {
        GlassPanel(spacing: 9) {
            GlassSectionHeader("Najczęstsze słowa", systemImage: "list.number")
            ForEach(words) { word in
                HStack {
                    Text(verbatim: word.word)
                        .foregroundStyle(GlassColor.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(verbatim: "\(word.count)×")
                        .foregroundStyle(GlassColor.textSecondary)
                        .monospacedDigit()
                }
                .font(GlassFont.body)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
