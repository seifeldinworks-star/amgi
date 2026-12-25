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
    /// The three curves of RWKV where it sets the dates. Those of FSRS are drawn
    /// from `stability`.
    let fading: [ForgettingCurve]

    public init(stability: IntervalsBuckets, fading: [ForgettingCurve] = []) {
        self.stability = stability
        self.fading = fading
    }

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

    /// How fast a weak, a usual and a strong card fade.
    var curves: [ForgettingCurve] {
        guard fading.isEmpty else { return fading }
        let lasting = [0.25, 0.5, 0.75].compactMap { stability(atShare: $0) }
        guard lasting.count == 3 else { return [] }
        let span = Double(max(7, min(365, lasting[1] * 3))), steps = 24
        return lasting.map(Double.init).map { days in
            ForgettingCurve(lasts: days, span: span, recall: (0...steps).map {
                Self.recall(after: ForgettingCurve.day($0, of: steps, span: span), stability: days)
            })
        }
    }

    private struct Line {
        let name: String
        let color: Color
        let curve: ForgettingCurve

        var days: Int { max(1, Int(curve.lasts.rounded())) }
    }

    private var lines: [Line] {
        zip([
            (L("Weak cards"), palette.fill(.danger)),
            (L("Usual cards"), palette.fill(.warning)),
            (L("Strong cards"), palette.fill(.positive)),
        ], curves).map { Line(name: $0.0, color: $0.1, curve: $1) }
    }

    public var body: some View {
        let lines = lines
        ChartCard(
            title: L("How Fast You Forget"), icon: .curve,
            subtitle: lines.dropFirst().first.map {
                L("After a review, half of your cards stay above 90% for \($0.days) days or longer.")
            }
        ) {
            if lines.isEmpty {
                ChartPlaceholder(text: L("No review data"))
            } else {
                Chart {
                    ForEach(points(lines)) { point in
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
                .chartXScale(domain: 0...lines[0].curve.span)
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

    private func points(_ lines: [Line]) -> [Point] {
        lines.enumerated().flatMap { place, line in
            line.curve.points.enumerated().map { step, point in
                Point(id: place * 100 + step, line: line.name, day: point.day, recall: max(0.5, point.recall))
            }
        }
    }
}

#if DEBUG
#Preview {
    ForgettingCurveChart(stability: .sample).padding()
}
#endif
