//
//  DayStreak.swift
//  AnkiKit
//
//  Created by Vladimir Gusev on 20.08.2026.
//

/// Days of study in a row. The engine counts them, by the one rule in
/// `streak.rs`, so no two screens and no Mac ever show different streaks.
public struct DayStreak: Equatable, Sendable {
    /// Days with at least one review. A frozen day is not counted.
    public var days: Int
    /// The missed days inside the streak that a freeze covered: `-1` is yesterday.
    public var frozen: Set<Int>

    public init(days: Int = 0, frozen: Set<Int> = []) {
        self.days = days
        self.frozen = frozen
    }
}
