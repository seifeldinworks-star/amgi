//
//  RetentionSummary.swift
//  StatsCharts
//

public import AnkiKit

/// How much the user remembers of the cards that come back.
public struct RetentionSummary: Equatable, Sendable {
    public struct Rate: Equatable, Sendable {
        public var passed = 0
        public var tests = 0

        public init(passed: Int = 0, tests: Int = 0) {
            self.passed = passed
            self.tests = tests
        }

        /// Fewer answers say more about chance than about memory.
        static let testsNeeded = 20

        var share: Double? { tests > 0 ? Double(passed) / Double(tests) : nil }
        var isJudged: Bool { tests >= Self.testsNeeded }

        static func - (whole: Self, part: Self) -> Self {
            Self(passed: max(0, whole.passed - part.passed), tests: max(0, whole.tests - part.tests))
        }
    }

    public var all = Rate()
    public var young = Rate()
    public var mature = Rate()
    /// How much better than in the time before, in shares of one.
    public var change: Double?

    public init(all: Rate = Rate(), young: Rate = Rate(), mature: Rate = Rate(), change: Double? = nil) {
        self.all = all
        self.young = young
        self.mature = mature
        self.change = change
    }

    /// - Parameter year: the last 365 days, which hold the time before a shorter
    ///   period.
    public init(_ graphs: GraphsSnapshot, year: GraphsSnapshot?, period: StatsPeriod) {
        let retention = graphs.trueRetention
        (young, mature) = switch period {
        case .day: Self.rates(retention.today)
        case .week: Self.rates(retention.week)
        case .month: Self.rates(retention.month)
        // Anki keeps no true retention of three months.
        case .threeMonths: Self.rates(graphs.buttons.threeMonths)
        case .year: Self.rates(retention.year)
        case .all: Self.rates(retention.allTime)
        }
        all = Self.sum(young, mature)

        guard let year else { return }
        // Both sides from the same count, so that they can be compared.
        let recent: Rate, longer: Rate
        switch period {
        case .day: (recent, longer) = (Self.sum(year.trueRetention.today), Self.sum(year.trueRetention.week))
        case .week: (recent, longer) = (Self.sum(year.trueRetention.week), Self.sum(year.trueRetention.month))
        case .month: (recent, longer) = (Self.sum(year.buttons.oneMonth), Self.sum(year.buttons.threeMonths))
        case .threeMonths: (recent, longer) = (Self.sum(year.buttons.threeMonths), Self.sum(year.buttons.oneYear))
        case .year, .all: return
        }
        let before = longer - recent
        guard recent.isJudged, before.isJudged, let now = recent.share, let then = before.share else { return }
        change = now - then
    }

    private static func rates(_ count: TrueRetentionStats.TrueRetention) -> (Rate, Rate) {
        (
            Rate(passed: count.youngPassed, tests: count.youngPassed + count.youngFailed),
            Rate(passed: count.maturePassed, tests: count.maturePassed + count.matureFailed)
        )
    }

    /// Everything but Again was remembered.
    private static func rates(_ count: ButtonsBuckets.ButtonCounts) -> (Rate, Rate) {
        func rate(_ presses: [Int]) -> Rate {
            Rate(passed: presses.dropFirst().reduce(0, +), tests: presses.reduce(0, +))
        }
        return (rate(count.young), rate(count.mature))
    }

    private static func sum(_ young: Rate, _ mature: Rate) -> Rate {
        Rate(passed: young.passed + mature.passed, tests: young.tests + mature.tests)
    }

    private static func sum(_ count: TrueRetentionStats.TrueRetention) -> Rate {
        let (young, mature) = rates(count)
        return sum(young, mature)
    }

    private static func sum(_ count: ButtonsBuckets.ButtonCounts) -> Rate {
        let (young, mature) = rates(count)
        return sum(young, mature)
    }
}
