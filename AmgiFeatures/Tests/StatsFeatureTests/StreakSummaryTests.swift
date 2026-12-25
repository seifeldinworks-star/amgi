//
//  StreakSummaryTests.swift
//  StatsFeatureTests
//
//  Created by Vladimir Gusev on 18.09.2026.
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import ConcurrencyExtras
import Dependencies
import StatsCharts
import Testing
@testable import StatsFeature

@MainActor
@Suite("Stats streak card")
struct StreakSummaryTests {

    private struct Boom: Error {}

    private func reviews(_ offsets: [Int: Int]) -> ReviewCountsAndTimes {
        var count: [Int: ReviewCountsAndTimes.Reviews] = [:]
        for (offset, n) in offsets {
            count[offset] = ReviewCountsAndTimes.Reviews(learn: n)
        }
        return ReviewCountsAndTimes(count: count)
    }

    @Test("the comparison is the last 30 active days against the 30 before them")
    func comparisonSpansTwoAdjacentMonths() {
        let r = reviews([0: 1, -1: 1, -2: 1, -10: 1, -29: 1, -30: 1, -59: 1])
        let summary = StreakSummary(DayStreak(days: 3), reviews: r.count)

        #expect(summary.days == 3)
        #expect(summary.comparison == 3)    // 5 − 2
    }

    @Test("the week shows the day a freeze saved")
    func weekShowsTheFrozenDay() {
        let r = reviews([0: 1, -2: 1, -3: 1])
        #expect(StreakSummary(DayStreak(days: 3, frozen: [-1]), reviews: r.count).week.map(\.state)
            == [.missed, .missed, .missed, .studied, .studied, .frozen, .studied])
        #expect(StreakSummary(DayStreak(days: 1), reviews: r.count).week.map(\.state)
            == [.missed, .missed, .missed, .studied, .studied, .missed, .studied])
    }

    @Test("the streak fetch asks for its own window, not the period's")
    func streakFetchIgnoresThePeriod() async {
        let requested = LockIsolated<[Int]>([])
        let model = withDependencies {
            $0.statsClient.fetchGraphs = { _, days in
                requested.withValue { $0.append(days) }
                return GraphsSnapshot()
            }
        } operation: {
            StatsDashboardModel()
        }

        await model.loadStats(search: "", days: StatsPeriod.day.days)
        await model.loadStreak(search: "")

        #expect(requested.value == [1, StreakCalculator.window])
    }

    @Test("a failed streak fetch clears the card rather than leaving a stale streak")
    func failedFetchClearsTheStreak() async {
        let shouldThrow = LockIsolated(false)
        let (model, store) = withDependencies {
            $0.statsClient.fetchGraphs = { _, _ in
                if shouldThrow.value { throw Boom() }
                return GraphsSnapshot(reviews: ReviewCountsAndTimes(
                    count: [0: ReviewCountsAndTimes.Reviews(learn: 4)]
                ))
            }
            $0.statsClient.streak = { totals, _ in DayStreak(days: totals.count) }
        } operation: {
            @Dependency(\.collectionStore) var store
            return (StatsDashboardModel(), store)
        }

        await model.loadStreak(search: "")
        #expect(model.streak?.days == 1)
        #expect(model.heatmap != nil)

        shouldThrow.setValue(true)
        store.invalidateAll()
        await model.loadStreak(search: "")
        #expect(model.streak == nil)
        #expect(model.heatmap == nil)
    }
}
