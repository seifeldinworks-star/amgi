//
//  ChartNumbersTests.swift
//  StatsFeatureTests
//

import AnkiKit
@testable import StatsCharts
import Testing

@MainActor
@Suite("Numbers shown on the stats charts")
struct ChartNumbersTests {
    @Test("the engine's ease is already a percentage")
    func easeIsNotDividedAgain() {
        let chart = EaseChart(eases: EaseBuckets(eases: [250: 3, 252: 1, 130: 2], average: 250))
        #expect(chart.averageLabel == "250%")
        #expect(chart.chartData.map(\.start) == [130, 250])
        #expect(chart.chartData.map(\.count) == [2, 4])
    }

    @Test("no cards means no average")
    func emptyEase() {
        #expect(EaseChart(difficulty: EaseBuckets()).averageLabel == "---")
    }

    @Test("failing everything is 0%, answering nothing is no data")
    func zeroRetentionIsNotMissing() {
        #expect(RetentionChart.rate(passed: 0, failed: 4) == 0)
        #expect(RetentionChart.rate(passed: 3, failed: 1) == 0.75)
        #expect(RetentionChart.rate(passed: 0, failed: 0) == nil)
    }

    @Test("the period total counts filtered decks")
    func filteredReviewsCount() {
        let card = PeriodStatsCard(
            period: .week,
            today: TodayCounts(),
            reviews: ReviewCountsAndTimes(
                count: [0: .init(learn: 1, filtered: 5), -6: .init(mature: 2), -7: .init(young: 9)],
                time: [0: .init(learn: 1000, filtered: 5000)]
            )
        )
        #expect(card.aggregated.total == 8)
        #expect(card.aggregated.timeMillis == 6000)
    }

    @Test("a daily average counts the days off")
    func averageCoversTheWholePeriod() {
        #expect((-6...0).dailyAverage(of: 14) == "2")
        #expect(StatsPeriod.month.pastDays(in: [0]).dailyAverage(of: 45) == "1.5")
    }
}
