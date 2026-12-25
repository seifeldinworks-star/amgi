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

    /// Promises of about the same size, and what became of them.
    public struct Promise: Equatable, Sendable, Decodable {
        public let answers: Int
        /// The shares of cards that were promised and that were remembered.
        public let promised: Double
        public let recalled: Double

        public init(answers: Int, promised: Double, recalled: Double) {
            self.answers = answers
            self.promised = promised
            self.recalled = recalled
        }
    }

    /// What each engine promised at an answer for the day the card came back,
    /// the smallest promises first. A date is worth as much as such a promise.
    public struct Promises: Equatable, Sendable, Decodable {
        public let fsrs: [Promise]
        public let rwkv: [Promise]

        public init(fsrs: [Promise] = [], rwkv: [Promise] = []) {
            self.fsrs = fsrs
            self.rwkv = rwkv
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

    /// How RWKV did at one job.
    public struct Contest: Equatable, Sendable {
        /// How much less error RWKV makes than FSRS.
        public let gain: MemoryTrial.Gain
        /// The same for each stretch of the past alone, the newest last.
        public let periods: [Double]
        public let checks: Checks
        public let verdict: MemoryTrial.Verdict

        public init(gain: MemoryTrial.Gain, periods: [Double], checks: Checks, verdict: MemoryTrial.Verdict) {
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
    public let promises: Promises
    /// Whether the deck options have FSRS on. Without it Anki's older rules set
    /// the dates and neither engine does.
    public let isFsrsOn: Bool
    /// What RWKV expects of each card now. Empty unless it has passed.
    public let recall: [CardID: Double]

    public init(
        predictions: Int, days: Int, known: Contest, dates: Contest, comingBack: ComingBack,
        sure: Sure, promises: Promises = Promises(), isFsrsOn: Bool = true, recall: [CardID: Double] = [:]
    ) {
        self.predictions = predictions
        self.days = days
        self.known = known
        self.dates = dates
        self.comingBack = comingBack
        self.sure = sure
        self.promises = promises
        self.isFsrsOn = isFsrsOn
        self.recall = recall
    }
}

extension [EngineDuel.Promise] {
    /// How far a promise usually was from what came. Zero without any.
    public var miss: Double {
        let answers = reduce(0) { $0 + $1.answers }
        return reduce(0) { $0 + abs($1.promised - $1.recalled) * Double($1.answers) } / Double(Swift.max(1, answers))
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
