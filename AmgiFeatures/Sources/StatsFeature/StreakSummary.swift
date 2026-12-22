//
//  StreakSummary.swift
//  StatsFeature
//
//  Created by Vladimir Gusev on 18.09.2026.
//

import AppCore
import AnkiKit
import Foundation
import StatsCharts

struct StreakSummary: Equatable {
    let days: Int
    let comparison: Int
    /// The last seven days, today last.
    let week: [StreakDay]

    init(days: Int, comparison: Int, week: [StreakDay] = []) {
        self.days = days
        self.comparison = comparison
        self.week = week
    }

    init(reviews: [Int: ReviewCountsAndTimes.Reviews], today: Date = .now, freezes: Bool? = nil) {
        let streak = StreakCalculator.read(reviews: reviews, freezes: freezes)
        days = streak.days
        comparison = StreakCalculator.activeDays(reviews: reviews, in: -29...0)
            - StreakCalculator.activeDays(reviews: reviews, in: -59...(-30))
        week = (-6...0).map { offset in
            StreakDay(
                offset: offset, today: today,
                state: (reviews[offset]?.total ?? 0) > 0 ? .studied : streak.frozen.contains(offset) ? .frozen : .missed
            )
        }
    }
}
