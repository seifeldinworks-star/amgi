//
//  DeckFinish.swift
//  AnkiKit
//

/// How long a deck takes until its last new card is learned, with every review
/// on the way. How that is counted is in `finish.rs`.
public struct DeckFinish: Equatable, Sendable {
    public struct Plan: Equatable, Sendable {
        /// From today to the last new card, today included.
        public let days: Int
        public let seconds: Double

        public init(days: Int, seconds: Double) {
            self.days = days
            self.seconds = seconds
        }
    }

    /// For one to seven days of study a week.
    public let plans: [Plan]
    /// How many days a week the user studied lately. Nil in the first week.
    public let usualDays: Int?
    /// Where the truth lies as a rule, as a share of the estimate.
    public let likely: ClosedRange<Double>
    /// False in the first study days and in those after a long break, while the
    /// numbers still move a lot.
    public let isSettled: Bool

    public init(plans: [Plan], usualDays: Int?, likely: ClosedRange<Double>, isSettled: Bool) {
        self.plans = plans
        self.usualDays = usualDays
        self.likely = likely
        self.isSettled = isSettled
    }
}
