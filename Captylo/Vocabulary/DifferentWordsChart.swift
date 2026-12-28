import Charts
import SwiftUI

/// How many different words each day had, as bars, with the day under the pointer (Mac) or finger
/// (iOS) in the line below. Shared by both apps, in the style of `VocabularyChart`.
@MainActor
struct DifferentWordsChart: View {
    let report: VocabularyReport
    let range: Int
    let style: VocabularyChart.Style

    @State private var selectedDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            chart
            detail
        }
    }

    private var chart: some View {
        Chart {
            ForEach(report.dailyDifferent) { day in
                BarMark(x: .value("Dzień", day.date, unit: .day), y: .value("Różne słowa", day.count))
                    .foregroundStyle(style.line.opacity(selectedDate == nil || day.id == shown?.id ? 1 : 0.45))
                    .accessibilityLabel(Text(verbatim: VocabularyChart.dateText(day.date)))
                    .accessibilityValue(Text(verbatim: "\(day.count)"))
            }
        }
        .chartXScale(domain: report.span)
        .chartXSelection(value: $selectedDate)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .foregroundStyle(style.grid)
                AxisValueLabel {
                    if let number = value.as(Int.self) {
                        Text(verbatim: VocabularyReport.number(number))
                            .font(style.labelFont)
                            .foregroundStyle(style.label)
                    }
                }
            }
        }
        .chartXAxis { VocabularyChart.dayAxis(range: range, style: style) }
    }

    /// The picked day, else today.
    private var shown: VocabularyReport.DayCount? {
        guard let selectedDate else { return report.dailyDifferent.last }
        return report.dailyDifferent.last { $0.date <= selectedDate } ?? report.dailyDifferent.first
    }

    @ViewBuilder
    private var detail: some View {
        if let shown {
            HStack(spacing: 6) {
                Text(verbatim: VocabularyChart.dateText(shown.date))
                    .foregroundStyle(style.label)
                Text("Różne słowa: \(VocabularyReport.number(shown.count))")
                    .fontWeight(.semibold)
            }
            .font(style.detailFont)
            .foregroundStyle(style.text)
            .lineLimit(1)
        }
    }
}
