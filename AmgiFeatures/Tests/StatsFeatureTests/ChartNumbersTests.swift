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
        // Easy, medium and hard: a low ease is hard.
        #expect(chart.bands.map(\.count) == [4, 0, 2])
        // A low difficulty is easy.
        #expect(EaseChart(difficulty: EaseBuckets(eases: [10: 1, 50: 2, 95: 4], average: 80)).bands.map(\.count) == [1, 2, 4])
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

    @Test("the memory card compares a period with the time before it")
    func retentionSummary() throws {
        var stats = TrueRetentionStats()
        stats.week = .init(youngPassed: 45, youngFailed: 5)
        stats.month = .init(youngPassed: 85, youngFailed: 15)
        let graphs = GraphsSnapshot(trueRetention: stats)

        let week = RetentionSummary(graphs, year: graphs, period: .week)
        #expect(week.all == .init(passed: 45, tests: 50))
        // 90% now, 40 of 50 before.
        #expect(abs(try #require(week.change) - 0.1) < 0.0001)
        #expect(MemoryCard(retention: week, target: 0.9).headline.contains("9"))
        #expect(MemoryCard(retention: week, target: 0.8).targetLine?.contains("10") == true)
        #expect(MemoryCard(retention: week, target: nil).targetLine == nil)

        // Four answers are no trend.
        stats.month = .init(youngPassed: 48, youngFailed: 6)
        #expect(RetentionSummary(graphs, year: GraphsSnapshot(trueRetention: stats), period: .week).change == nil)
        #expect(RetentionSummary(graphs, year: nil, period: .week).change == nil)
        #expect(RetentionSummary(GraphsSnapshot(), year: nil, period: .month).all.share == nil)
    }

    @Test("a hundred dots, whatever is rounded")
    func dots() {
        #expect(RetrievabilityChart.dots(for: [1, 1, 1]).reduce(0, +) == 100)
        #expect(RetrievabilityChart.dots(for: [0, 0]) == [0, 0])
        #expect(RetrievabilityChart.dots(for: [150, 50, 0]) == [75, 25, 0])
        let chart = RetrievabilityChart(retrievability: RetrievabilityBuckets(
            retrievability: [100: 1, 90: 2, 85: 3, 70: 4, 69: 5, 50: 6, 49: 7, 0: 8]
        ))
        #expect(chart.counts == [3, 7, 11, 15])
    }

    @Test("the forgetting curve is at 90% on the day FSRS says so")
    func forgettingCurve() {
        #expect(abs(ForgettingCurveChart.recall(after: 12, stability: 12) - 0.9) < 0.0001)
        #expect(ForgettingCurveChart.recall(after: 0, stability: 12) == 1)
        #expect(ForgettingCurveChart.recall(after: 40, stability: 12) < 0.9)
        let chart = ForgettingCurveChart(stability: IntervalsBuckets(intervals: [2: 25, 10: 25, 30: 50]))
        #expect(chart.stability(atShare: 0.5) == 10)
        #expect(ForgettingCurveChart(stability: IntervalsBuckets()).stability(atShare: 0.5) == nil)
        #expect(chart.curves.map(\.lasts) == [2, 10, 30] && chart.curves.allSatisfy { $0.span == 30 })
        #expect(ForgettingCurveChart(stability: IntervalsBuckets()).curves.isEmpty)
        let fading = [5.0, 18, 60].map { ForgettingCurve(lasts: $0, span: 54, recall: [1, 0.9, 0.8]) }
        #expect(ForgettingCurveChart(stability: chart.stability, fading: fading).curves == fading)
        #expect(fading[0].points.map(\.day) == [0, 13.5, 54])
    }

    @Test("long periods are drawn in equal steps that lose no day")
    func dayBins() {
        let year = DayBins(-364...0, anchoredAtEnd: true)
        #expect(year.bins.count <= DayBins.most)
        #expect(year.bins.reduce(0) { $0 + $1.days.count } == 365)
        #expect(year.bins.last?.days.upperBound == 0)
        #expect(year.bins.last?.days.count == year.size)
        let week = DayBins(0...6, anchoredAtEnd: false)
        #expect(week.bins.map(\.days) == (0...6).map { $0...$0 })
        #expect(DayBins(0...99, anchoredAtEnd: false).bins.last?.days.upperBound == 99)
    }

    @Test("cards added pile up and reach both ends")
    func addedSteps() {
        let steps = AddedChart(added: AddedSeries(added: [-3: 2, -1: 5, -20: 9]), period: .week).steps(in: -6...0)
        #expect(steps.map(\.day) == [-6, -3, -1, 0])
        #expect(steps.map(\.total) == [0, 2, 7, 7])
    }

    @Test("the best hour needs enough answers")
    func bestHour() {
        var hours = [HoursBuckets.Hour](repeating: .init(), count: 24)
        hours[3] = .init(total: 5, correct: 5)
        hours[9] = .init(total: 200, correct: 190)
        hours[20] = .init(total: 300, correct: 240)
        #expect(HourlyChart(hours: HoursBuckets(oneMonth: hours), period: .month).bestHour == 9)
        #expect(HourlyChart(hours: HoursBuckets(), period: .month).bestHour == nil)
    }

    @Test("a daily average counts the days off")
    func averageCoversTheWholePeriod() {
        #expect((-6...0).dailyAverage(of: 14) == "2")
        #expect(StatsPeriod.month.pastDays(in: [0]).dailyAverage(of: 45) == "1.5")
    }
}
