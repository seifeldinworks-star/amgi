//
//  DayStreak.swift
//  AnkiKit
//
//  Created by Vladimir Gusev on 20.08.2026.
//

/// Consecutive-day review-streak counting.
///
/// One algorithm, in the lowest module every caller can see, so the Library
/// card, the widget and the Stats dashboard never show different streaks.
///
/// Keys are day offsets: `0` is today, `-1` yesterday, and so on.
public struct DayStreak: Equatable, Sendable {
    /// Days with at least one review. A frozen day is not counted.
    public var days = 0
    /// The missed days inside the streak that a freeze covered.
    public var frozen: Set<Int> = []

    /// A freeze covers one missed day, and the next one is ready a week later.
    public static let daysPerFreeze = 7

    /// Consecutive days with at least one review, counting backward from
    /// today — or from yesterday when today has none, so an unstarted day
    /// doesn't read as a broken streak.
    ///
    /// - Parameter window: how many days back to consider. Pass the range the
    ///   caller actually loaded; a window shorter than the data silently caps
    ///   the result.
    /// - Parameter freezes: whether a single missed day a week is forgiven.
    public init(totals: [Int: Int], window: Int, freezes: Bool = false) {
        guard window > 0 else { return }
        var pending: Int?
        var lastFrozen: Int?
        for offset in stride(from: (totals[0] ?? 0) > 0 ? 0 : -1, through: -(window - 1), by: -1) {
            if (totals[offset] ?? 0) > 0 {
                days += 1
                // Only a day with studying on both sides was saved by a freeze;
                // the day before the first review ever was not.
                if let covered = pending { frozen.insert(covered) }
                pending = nil
            } else {
                guard freezes, pending == nil, lastFrozen.map({ $0 - offset >= Self.daysPerFreeze }) ?? true else { break }
                pending = offset
                lastFrozen = offset
            }
        }
    }

    public static func count(totals: [Int: Int], window: Int, freezes: Bool = false) -> Int {
        DayStreak(totals: totals, window: window, freezes: freezes).days
    }
}
