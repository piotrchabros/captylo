import SwiftUI

/// The variation of the last 2000 words with its change, and as it was after each day as a line.
@MainActor
struct VocabularyVariationPanel: View {
    let report: VocabularyReport
    @Binding var range: Int
    /// Replaces the number and the chart.
    let message: String?

    private static let chartStyle = VocabularyChart.Style(
        line: GlassColor.highlight,
        grid: GlassColor.separator,
        label: Color.white.opacity(0.62),
        text: GlassColor.textPrimary,
        labelFont: GlassFont.ui(11),
        detailFont: GlassFont.ui(12, .medium)
    )

    var body: some View {
        GlassPanel(spacing: 14) {
            GlassSectionHeader("Wariacja", systemImage: MainSection.bogactwo.symbol) {
                GlassSegmentedPicker(
                    selection: $range,
                    segments: VocabularyReport.ranges.map { GlassSegment($0, title: Text("\($0) d")) }
                )
                .accessibilityLabel(Text("Zakres"))
            }
            if let message {
                Text(message)
                    .font(GlassFont.body)
                    .foregroundStyle(GlassColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let variation = report.variation {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(verbatim: VocabularyReport.percent(variation))
                        .font(GlassFont.hero(52))
                        .foregroundStyle(GlassColor.textPrimary)
                        .contentTransition(.numericText())
                    if let change = report.change {
                        Text(verbatim: VocabularyReport.changeText(change))
                            .font(GlassFont.bodyMedium)
                            .foregroundStyle(GlassColor.textPrimary)
                        Text("wobec stanu sprzed \(range) dni")
                            .font(GlassFont.caption)
                            .foregroundStyle(GlassColor.textSecondary)
                    }
                }
                VocabularyChart(report: report, range: range, showsWords: range <= 7, style: Self.chartStyle)
                    .frame(height: 220)
            }
            Text("Ile z ostatnich 2000 podyktowanych słów jest różnych. Odmiany jednego słowa liczą się jako to samo słowo. 100% znaczy, że nic się nie powtarza: to kierunek, nie wynik do osiągnięcia.")
                .font(GlassFont.caption)
                .foregroundStyle(GlassColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
