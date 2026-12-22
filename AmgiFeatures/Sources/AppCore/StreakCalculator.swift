//
//  StreakCalculator.swift
//  AppCore
//
//  Created by Vladimir Gusev on 14.05.2026.
//

public import AnkiKit
import Sharing

/// Consecutive-day review-streak math. Pulled from `WriteWidgetSnapshot`
/// so the widget writer and the Library hero card share one rule.
///
/// `reviews` is the same `[Int: ReviewCountsAndTimes.Reviews]` shape
/// returned by `StatsClient.fetchGraphs(...).reviews.count` — key 0
/// is today, -1 is yesterday, etc.
public enum StreakCalculator {
    /// How many days of reviews to load for a streak. The same everywhere, so
    /// no screen stops counting before another.
    public static let window = 365

    /// Consecutive days backward from today (or yesterday, if today is empty)
    /// with at least one review. A missed day a week is forgiven unless the
    /// user turned that off.
    public static func read(
        reviews: [Int: ReviewCountsAndTimes.Reviews], window: Int = window, freezes: Bool? = nil
    ) -> DayStreak {
        @Shared(.streakFreeze) var streakFreeze
        return DayStreak(totals: reviews.mapValues(\.total), window: window, freezes: freezes ?? streakFreeze)
    }

    public static func streak(
        reviews: [Int: ReviewCountsAndTimes.Reviews], window: Int = window, freezes: Bool? = nil
    ) -> Int {
        read(reviews: reviews, window: window, freezes: freezes).days
    }

    public static func activeDays(
        reviews: [Int: ReviewCountsAndTimes.Reviews],
        in offsets: ClosedRange<Int>
    ) -> Int {
        offsets.count { offset in
            (reviews[offset]?.total ?? 0) > 0
        }
    }

    /// Per-day totals for the last `days` calendar days, oldest first.
    /// Missing offsets render as 0.
    public static func lastNDaysTotals(reviews: [Int: ReviewCountsAndTimes.Reviews], days: Int) -> [Int] {
        (-(days - 1)...0).map { offset in
            reviews[offset]?.total ?? 0
        }
    }

}
