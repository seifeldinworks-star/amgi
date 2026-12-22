//
//  MemoryTrial.swift
//  AnkiKit
//

/// What a test on past answers found: whether FSRS would predict the user's
/// memory better if every answer also taught the topic and the system of its
/// card. The test itself and what counts as passing are in `memory-layers`.
public struct MemoryTrial: Equatable, Sendable {
    /// Where one card belongs. The numbers are the caller's own.
    public struct Card: Equatable, Sendable {
        public let id: CardID
        public let system: Int
        /// Numbered across all systems; each topic is in one.
        public let topic: Int

        public init(id: CardID, system: Int, topic: Int) {
            self.id = id
            self.system = system
            self.topic = topic
        }
    }

    public enum Verdict: String, Decodable, Sendable {
        /// Too few answers to tell.
        case tooEarly
        case passed
        /// FSRS alone predicts as well.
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

    /// What was expected of the systems that looked weakest beforehand, and
    /// what came, as shares of cards remembered.
    public struct Weakest: Equatable, Sendable, Decodable {
        public let answers: Int
        public let recalled: Double
        public let fsrs: Double
        public let layers: Double

        public init(answers: Int, recalled: Double, fsrs: Double, layers: Double) {
            self.answers = answers
            self.recalled = recalled
            self.fsrs = fsrs
            self.layers = layers
        }
    }

    /// How long the cards of a group last, compared with all the others.
    public struct Standing: Equatable, Sendable, Decodable {
        /// 0.8 lasts about a fifth shorter.
        public let lasting: Double
        /// Whether the answers show for sure that it differs.
        public let isClear: Bool

        public init(lasting: Double, isClear: Bool) {
            self.lasting = lasting
            self.isClear = isClear
        }

        private enum CodingKeys: String, CodingKey {
            case lasting, isClear = "is_clear"
        }
    }

    /// The conditions for passing: enough answers, a gain that matters, one
    /// that is no luck, and one that comes from systems and topics.
    public struct Checks: Equatable, Sendable {
        public let isEnough: Bool
        public let isBetter: Bool
        public let isSteady: Bool
        public let isFromGroups: Bool

        public init(isEnough: Bool, isBetter: Bool, isSteady: Bool, isFromGroups: Bool) {
            self.isEnough = isEnough
            self.isBetter = isBetter
            self.isSteady = isSteady
            self.isFromGroups = isFromGroups
        }
    }

    public let predictions: Int
    public let days: Int
    public let gain: Gain
    /// The part of it that systems and topics add.
    public let gainFromGroups: Gain
    public let weakest: Weakest
    public let checks: Checks
    public let verdict: Verdict
    /// By the caller's numbers; nil without answers.
    public let systems: [Standing?]
    public let topics: [Standing?]

    public init(
        predictions: Int, days: Int, gain: Gain, gainFromGroups: Gain, weakest: Weakest, checks: Checks,
        verdict: Verdict, systems: [Standing?] = [], topics: [Standing?] = []
    ) {
        self.predictions = predictions
        self.days = days
        self.gain = gain
        self.gainFromGroups = gainFromGroups
        self.weakest = weakest
        self.checks = checks
        self.verdict = verdict
        self.systems = systems
        self.topics = topics
    }
}
