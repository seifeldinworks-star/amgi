//
//  ForgettingCurveChart.swift
//  StatsCharts
//

public import AnkiKit
import Charts
public import SwiftUI
import Theme
import UI

/// How fast cards fade after a review: a weak, a usual and a strong card.
public struct ForgettingCurveChart: View {
    /// Days until the chance to know a card has fallen to 90%, by card count.
    let stability: IntervalsBuckets

    public init(stability: IntervalsBuckets) { self.stability = stability }

    @Environment(\.palette) private var palette

    private struct Point: Identifiable {
        let id: Int
        let line: String
        let day: Double
        let recall: Double
    }

    /// The stability that this share of the cards does not go beyond.
    func stability(atShare share: Double) -> Int? { stability.value(atShare: share).map { max(1, $0) } }

    /// FSRS puts 90% exactly at the stability. How the curve bends elsewhere
    /// differs a little between parameter sets; this is the bend of the defaults.
    static func recall(after days: Double, stability: Double) -> Double {
        let decay = -0.1542
        let factor = pow(0.9, 1 / decay) - 1
        return pow(1 + factor * days / stability, decay)
    }

    private var lines: [(name: String, days: Int, color: Color)] {
        [
            (L("Weak cards"), 0.25, palette.fill(.danger)),
            (L("Usual cards"), 0.5, palette.fill(.warning)),
            (L("Strong cards"), 0.75, palette.fill(.positive)),
        ].compactMap { name, share, color in stability(atShare: share).map { (name, $0, color) } }
    }

    public var body: some View {
        let lines = lines
        ChartCard(
            title: L("How Fast You Forget"), icon: .curve,
            subtitle: stability(atShare: 0.5).map {
                L("After a review, half of your cards stay above 90% for \($0) days or longer.")
            }
        ) {
            if lines.isEmpty {
                ChartPlaceholder(text: L("No review data"))
            } else {
                let span = Double(max(7, min(365, lines[lines.count / 2].days * 3)))
                Chart {
                    ForEach(points(lines, span: span)) { point in
                        LineMark(x: .value(L("Day"), point.day), y: .value(L("Remembered"), point.recall * 100))
                            .foregroundStyle(by: .value(L("Type"), point.line))
                            .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round))
                    }
                    RuleMark(y: .value(L("Remembered"), 90))
                        .foregroundStyle(palette.textTertiary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .chartForegroundStyleScale(domain: lines.map(\.name), range: lines.map(\.color))
                .chartLegend(.hidden)
                .chartYScale(domain: 50...100)
                .chartXScale(domain: 0...span)
                .chartYAxis {
                    AxisMarks(values: [50, 70, 90, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel { Text(ChartSpeech.percent(value.as(Double.self) ?? 0)) }
                    }
                }
                .chartXAxisLabel(L("Days after a review"))
                .frame(height: ChartSize.height)
                .accessibilityHidden(true)
                ChartLegend(items: lines.map { ($0.color, $0.name, ChartSpeech.count($0.days, .day)) })
            }
        }
    }

    private func points(_ lines: [(name: String, days: Int, color: Color)], span: Double) -> [Point] {
        let steps = 24
        return lines.enumerated().flatMap { place, line in
            (0...steps).map { step in
                let day = span * Double(step) / Double(steps)
                return Point(
                    id: place * 100 + step, line: line.name, day: day,
                    recall: max(0.5, Self.recall(after: day, stability: Double(line.days)))
                )
            }
        }
    }
}

#if DEBUG
#Preview {
    ForgettingCurveChart(stability: .sample).padding()
}
#endif
