//
//  ReviewsChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import Charts
public import AnkiKit

public struct ReviewsChart: View {
    let reviews: ReviewCountsAndTimes
    let period: StatsPeriod

    public init(reviews: ReviewCountsAndTimes, period: StatsPeriod) {
        self.reviews = reviews
        self.period = period
    }

    @Environment(\.palette) private var palette

    private struct ReviewEntry: Identifiable {
        static let typeCount = 5

        var id: Int { day * Self.typeCount + typeIndex }
        let day: Int
        let typeIndex: Int
        let type: String
        let count: Int
        let color: Color
    }

    private func entries(in days: ClosedRange<Int>) -> [ReviewEntry] {
        let types: [(String, KeyPath<ReviewCountsAndTimes.Reviews, Int>, Color)] = [
            (L("Learn"), \.learn, palette.cardStateNew),
            (L("Relearn"), \.relearn, palette.cardStateRelearn),
            (L("Young"), \.young, palette.cardStateReview),
            (L("Mature"), \.mature, palette.cardStateMature),
            (L("Filtered"), \.filtered, palette.textTertiary),
        ]
        var result: [ReviewEntry] = []
        for (day, rev) in reviews.count where days.contains(day) {
            for (typeIndex, (name, kp, color)) in types.enumerated() {
                let value = rev[keyPath: kp]
                if value > 0 {
                    result.append(ReviewEntry(
                        day: day, typeIndex: typeIndex,
                        type: name, count: value, color: color
                    ))
                }
            }
        }
        return result.sorted(by: { $0.day < $1.day })
    }

    private func totalReviews(_ entries: [ReviewEntry]) -> Int {
        entries.reduce(0) { $0 + $1.count }
    }

    public var body: some View {
        let days = period.pastDays(in: reviews.count.keys)
        let entries = self.entries(in: days)
        ChartCard(title: L("Reviews")) {
            if entries.isEmpty {
                ChartPlaceholder(text: L("No review data"))
            } else {
                Chart(entries) { entry in
                    BarMark(
                        x: .value(L("Day"), entry.day),
                        y: .value(L("Count"), entry.count)
                    )
                    .foregroundStyle(by: .value(L("Type"), entry.type))
                    .accessibilityLabel("\(entry.type), \(ChartSpeech.day(entry.day))")
                    .accessibilityValue(ChartSpeech.count(entry.count, .review))
                }
                .chartForegroundStyleScale([
                    L("Learn"): palette.cardStateNew,
                    L("Relearn"): palette.cardStateRelearn,
                    L("Young"): palette.cardStateReview,
                    L("Mature"): palette.cardStateMature,
                    L("Filtered"): palette.textTertiary,
                ])
                .chartXScale(domain: days.dayChartDomain)
                .chartXAxis {
                    AxisMarks(values: days.dayChartTicks) { _ in
                        AxisGridLine()
                        AxisValueLabel()
                    }
                }
                .frame(height: ChartSize.height)
            }

            ChartFooter(items: [
                (L("Total"), totalReviews(entries).formatted()),
                (L("Avg/day"), days.dailyAverage(of: totalReviews(entries))),
            ])
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    ReviewsChart(reviews: .sampleYear, period: .month)
        .padding()
}
#endif
