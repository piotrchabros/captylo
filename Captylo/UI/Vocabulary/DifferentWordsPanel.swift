import SwiftUI

/// How many different words the whole range had, and each of its days.
@MainActor
struct DifferentWordsPanel: View {
    let report: VocabularyReport
    let range: Int

    var body: some View {
        GlassPanel(spacing: 14) {
            GlassSectionHeader("Różne słowa", systemImage: "chart.bar")
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(verbatim: VocabularyReport.number(report.different))
                    .font(GlassFont.hero(52))
                    .foregroundStyle(GlassColor.textPrimary)
                    .contentTransition(.numericText())
                Text("różnych słów łącznie w ostatnich \(range) dniach")
                    .font(GlassFont.caption)
                    .foregroundStyle(GlassColor.textSecondary)
            }
            DifferentWordsChart(report: report, range: range, style: VocabularyVariationPanel.chartStyle)
                .frame(height: 200)
            Text("Słupek pokazuje, ile różnych słów padło danego dnia. W sumie za cały okres każde słowo liczy się raz, choćby wracało codziennie. Nazwy własne i słowa takie jak „i” czy „w” są pominięte.")
                .font(GlassFont.caption)
                .foregroundStyle(GlassColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
