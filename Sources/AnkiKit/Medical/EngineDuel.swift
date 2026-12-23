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

    public let predictions: Int
    public let days: Int
    /// How much less error RWKV makes than FSRS.
    public let gain: MemoryTrial.Gain
    /// The same for each stretch of the past alone, the newest last.
    public let periods: [Double]
    public let comingBack: ComingBack
    public let sure: Sure
    public let checks: Checks
    public let verdict: MemoryTrial.Verdict
    /// What RWKV expects of each card now. Empty unless it has passed.
    public let recall: [CardID: Double]

    public init(
        predictions: Int, days: Int, gain: MemoryTrial.Gain, periods: [Double], comingBack: ComingBack,
        sure: Sure, checks: Checks, verdict: MemoryTrial.Verdict, recall: [CardID: Double] = [:]
    ) {
        self.predictions = predictions
        self.days = days
        self.gain = gain
        self.periods = periods
        self.comingBack = comingBack
        self.sure = sure
        self.checks = checks
        self.verdict = verdict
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
