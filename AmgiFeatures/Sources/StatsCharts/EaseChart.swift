//
//  EaseChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import Charts
public import AnkiKit

/// Card ease, or its FSRS counterpart, card difficulty. The engine sends both
/// as whole percents (250 is 250%), with the median as `average`.
public struct EaseChart: View {
    let buckets: EaseBuckets
    let isDifficulty: Bool

    public init(eases: EaseBuckets) {
        buckets = eases
        isDifficulty = false
    }

    public init(difficulty: EaseBuckets) {
        buckets = difficulty
        isDifficulty = true
    }

    @Environment(\.palette) private var palette

    /// Bars of 5%, keyed by where they start.
    var chartData: [(start: Int, count: Int)] {
        Dictionary(buckets.eases.map { ($0.key / 5 * 5, $0.value) }, uniquingKeysWith: +)
            .map { (start: $0.key, count: $0.value) }
            .sorted(by: { $0.start < $1.start })
    }

    var averageLabel: String {
        chartData.isEmpty ? "---" : ChartSpeech.percent(Double(buckets.average))
    }

    public var body: some View {
        ChartCard(
            title: isDifficulty ? L("Card Difficulty") : L("Card Ease"), summary: L("Avg: \(averageLabel)")
        ) {
            if chartData.isEmpty {
                ChartPlaceholder(text: isDifficulty ? L("No difficulty data") : L("No ease data"))
            } else {
                Chart(chartData, id: \.start) { item in
                    BarMark(
                        x: .value(isDifficulty ? L("Difficulty") : L("Ease"), item.start),
                        y: .value(L("Cards"), item.count)
                    )
                    .foregroundStyle(palette.fill(.warning).gradient)
                    .accessibilityLabel(isDifficulty ? L("\(item.start)% difficulty") : L("\(item.start)% ease"))
                    .accessibilityValue(ChartSpeech.count(item.count, .card))
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { value in
                        AxisGridLine()
                        if let v = value.as(Int.self) {
                            AxisValueLabel("\(v)%")
                        }
                    }
                }
                .frame(height: ChartSize.height)
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    VStack {
        EaseChart(eases: .sample)
        EaseChart(difficulty: EaseBuckets(eases: [10: 4, 35: 20, 52: 60, 77: 30], average: 53))
    }
    .padding()
}
#endif
