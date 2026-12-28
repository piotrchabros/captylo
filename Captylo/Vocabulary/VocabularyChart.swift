import Charts
import SwiftUI

/// The variation of each day as a line, with the day's most used word: above every point when
/// `showsWords`, and for the day under the pointer (Mac) or finger (iOS) in the line below.
/// Shared by both apps; each passes its own colours and fonts.
@MainActor
struct VocabularyChart: View {
    struct Style {
        var line: Color
        var grid: Color
        var label: Color
        var text: Color
        var labelFont: Font
        var detailFont: Font
    }

    let report: VocabularyReport
    let range: Int
    let showsWords: Bool
    let style: Style

    @State private var selectedDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            chart
            detail
        }
    }

    private var chart: some View {
        Chart {
            ForEach(report.points) { point in
                LineMark(x: .value("Dzień", point.date, unit: .day), y: .value("Wariacja", point.variation * 100))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(style.line)
                PointMark(x: .value("Dzień", point.date, unit: .day), y: .value("Wariacja", point.variation * 100))
                    .symbolSize(point.id == shown?.id ? 90 : 34)
                    .foregroundStyle(style.line)
                    .annotation(position: .top, spacing: 6) {
                        if showsWords, let word = point.topWord {
                            Text(verbatim: word)
                                .font(style.labelFont)
                                .foregroundStyle(style.text)
                                .lineLimit(1)
                        }
                    }
                    .accessibilityLabel(Text(verbatim: Self.dateText(point.date)))
                    .accessibilityValue(Text(verbatim: "\(VocabularyReport.percent(point.variation)) \(point.topWord ?? "")"))
            }
        }
        .chartXScale(domain: report.span)
        .chartYScale(domain: lowerBound...100)
        .chartXSelection(value: $selectedDate)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .foregroundStyle(style.grid)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: VocabularyReport.percent(number / 100))
                            .font(style.labelFont)
                            .foregroundStyle(style.label)
                    }
                }
            }
        }
        .chartXAxis { Self.dayAxis(range: range, style: style) }
    }

    @AxisContentBuilder
    static func dayAxis(range: Int, style: Style) -> some AxisContent {
        // Thirds of the range: a label starting in its last days has no room on a phone.
        AxisMarks(values: .stride(by: .day, count: range <= 7 ? 1 : range / 3)) { value in
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(verbatim: date.formatted(Date.FormatStyle(locale: AppLocale.current).day().month(range <= 7 ? .defaultDigits : .abbreviated)))
                        .font(style.labelFont)
                        .foregroundStyle(style.label)
                }
            }
        }
    }

    /// The picked day, else the latest one.
    private var shown: VocabularyReport.Point? {
        guard let selectedDate else { return report.points.last }
        // A point is drawn in the middle of its day.
        return report.points.min {
            abs($0.date.addingTimeInterval(43_200).timeIntervalSince(selectedDate))
                < abs($1.date.addingTimeInterval(43_200).timeIntervalSince(selectedDate))
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let shown {
            HStack(spacing: 6) {
                Text(verbatim: Self.dateText(shown.date))
                    .foregroundStyle(style.label)
                Text(verbatim: VocabularyReport.percent(shown.variation))
                    .fontWeight(.semibold)
                Spacer(minLength: 8)
                if let word = shown.topWord {
                    Text("Najczęściej: „\(word)” (\(shown.topCount)×)")
                }
            }
            .font(style.detailFont)
            .foregroundStyle(style.text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    /// The axis ends at the 100% the user aims for and starts a little under the lowest day.
    private var lowerBound: Double {
        let lowest = (report.points.map(\.variation).min() ?? 0.5) * 100
        return max(0, ((lowest - 5) / 10).rounded(.down) * 10)
    }

    static func dateText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: AppLocale.current).day().month(.abbreviated))
    }
}
