//
//  EngineDuel.swift
//  AnkiKit
//

/// What a test on past answers found: whether the RWKV network predicts the
/// user's memory better than FSRS. The test itself and what counts as passing
/// are in `memory-layers`.
public struct EngineDuel: Equatable, Sendable {
    /// What was expected in the first days after a break, and what came, as
    /// shares of cards remembered.
    public struct ComingBack: Equatable, Sendable, Decodable {
        public let answers: Int
        public let recalled: Double
        public let fsrs: Double
        public let rwkv: Double

        public init(answers: Int, recalled: Double, fsrs: Double, rwkv: Double) {
            self.answers = answers
            self.recalled = recalled
            self.fsrs = fsrs
            self.rwkv = rwkv
        }
    }

    /// What became of the latest cards RWKV was at least 95% sure of.
    public struct Sure: Equatable, Sendable, Decodable {
        /// From this chance on it counts as sure.
        public static let chance = 0.95

        public let answers: Int
        /// The share that was remembered.
        public let recalled: Double
        /// Whether that is as often as it said, so that such a card can wait.
        public let holds: Bool

        public init(answers: Int, recalled: Double, holds: Bool) {
            self.answers = answers
            self.recalled = recalled
            self.holds = holds
        }
    }

    /// The conditions for passing: enough answers, a gain that matters, one
    /// that is no luck, and one that is still there.
    public struct Checks: Equatable, Sendable {
        public let isEnough: Bool
        public let isBetter: Bool
        public let isSteady: Bool
        public let isCurrent: Bool

        public init(isEnough: Bool, isBetter: Bool, isSteady: Bool, isCurrent: Bool) {
            self.isEnough = isEnough
            self.isBetter = isBetter
            self.isSteady = isSteady
            self.isCurrent = isCurrent
        }
    }

    public enum Verdict: String, Decodable, Sendable {
        /// Too few answers to tell.
        case tooEarly
        case passed
        /// FSRS predicts as well.
        case failed
        /// A difference that could still be luck.
        case unclear
    }

    /// The share of error saved, and the range that very likely holds the truth.
    public struct Gain: Equatable, Sendable {
        public let share: Double
        public let low: Double
        public let high: Double

        public init(share: Double, low: Double, high: Double) {
            self.share = share
            self.low = low
            self.high = high
        }
    }

    /// How RWKV did at one job.
    public struct Contest: Equatable, Sendable {
        /// How much less error RWKV makes than FSRS.
        public let gain: Gain
        /// The same for each stretch of the past alone, the newest last.
        public let periods: [Double]
        public let checks: Checks
        public let verdict: Verdict

        public init(gain: Gain, periods: [Double], checks: Checks, verdict: Verdict) {
            self.gain = gain
            self.periods = periods
            self.checks = checks
            self.verdict = verdict
        }
    }

    public let predictions: Int
    public let days: Int
    /// Saying what the user remembers today.
    public let known: Contest
    /// Saying at an answer when the card will be forgotten, as a date needs it.
    public let dates: Contest
    public let comingBack: ComingBack
    public let sure: Sure
    /// Whether the deck options have FSRS on. Without it Anki's older rules set
    /// the dates and neither engine does.
    public let isFsrsOn: Bool
    /// What RWKV expects of each card now. Empty unless it has passed.
    public let recall: [CardID: Double]

    public init(
        predictions: Int, days: Int, known: Contest, dates: Contest, comingBack: ComingBack,
        sure: Sure, isFsrsOn: Bool = true, recall: [CardID: Double] = [:]
    ) {
        self.predictions = predictions
        self.days = days
        self.known = known
        self.dates = dates
        self.comingBack = comingBack
        self.sure = sure
        self.isFsrsOn = isFsrsOn
        self.recall = recall
    }
}

extension StudyData {
    /// The same cards with what a better engine expects of them. The others
    /// keep what they have.
    public func expecting(_ recall: [CardID: Double]) -> StudyData {
        guard !recall.isEmpty else { return self }
        var data = self
        data.cards = cards.map { card in
            guard card.recall != nil, let expected = recall[card.id] else { return card }
            return Card(
                id: card.id, note: card.note, deck: card.deck, isStarted: card.isStarted,
                isSuspended: card.isSuspended, isDue: card.isDue, interval: card.interval, lapses: card.lapses,
                recall: expected
            )
        }
        return data
    }
}
