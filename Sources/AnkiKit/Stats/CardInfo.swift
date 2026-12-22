public import Foundation

/// Everything the engine knows about one card, with all its answers.
public struct CardInfo: Sendable, Equatable {
    /// What FSRS remembers about the card.
    public struct Memory: Sendable, Equatable {
        /// Days until the chance of recall has dropped to 90 percent.
        public var stability: Double
        /// From 1, easy, to 10.
        public var difficulty: Double

        /// From 0 to 1, as Anki shows it.
        public var difficultyFraction: Double { min(max((difficulty - 1) / 9, 0), 1) }

        public init(stability: Double, difficulty: Double) {
            self.stability = stability
            self.difficulty = difficulty
        }
    }

    public struct Review: Sendable, Equatable {
        /// `manual` and `rescheduled` are changes to the date without an answer.
        public enum Kind: Sendable, Equatable {
            case learning, review, relearning, filtered, manual, rescheduled
        }

        public var date: Date
        public var kind: Kind
        /// Nil when the date changed without an answer.
        public var rating: Rating?
        /// Seconds until the card was due again.
        public var interval: Int
        public var secondsTaken: Double

        public init(date: Date, kind: Kind, rating: Rating?, interval: Int, secondsTaken: Double) {
            self.date = date
            self.kind = kind
            self.rating = rating
            self.interval = interval
            self.secondsTaken = secondsTaken
        }
    }

    public var note: NoteID
    public var deck: String
    /// Where the card goes back to, while it is in a filtered deck.
    public var homeDeck: String?
    public var notetype: String
    public var template: String
    public var preset: String
    public var added: Date
    public var firstReview: Date?
    public var latestReview: Date?
    /// Nil for a new card, which has a position in the queue instead.
    public var due: Date?
    public var position: Int?
    public var intervalDays: Int
    /// Percent. Zero for a new card, and without a meaning when FSRS is on.
    public var ease: Double
    public var reviews: Int
    public var lapses: Int
    public var averageSeconds: Double
    public var totalSeconds: Double
    public var usesFSRS: Bool
    public var memory: Memory?
    /// The chance of recalling the card now, from 0 to 1.
    public var retrievability: Double?
    public var desiredRetention: Double?
    /// Newest first.
    public var history: [Review]

    public init(
        note: NoteID,
        deck: String,
        homeDeck: String? = nil,
        notetype: String,
        template: String,
        preset: String,
        added: Date,
        firstReview: Date? = nil,
        latestReview: Date? = nil,
        due: Date? = nil,
        position: Int? = nil,
        intervalDays: Int = 0,
        ease: Double = 0,
        reviews: Int = 0,
        lapses: Int = 0,
        averageSeconds: Double = 0,
        totalSeconds: Double = 0,
        usesFSRS: Bool = false,
        memory: Memory? = nil,
        retrievability: Double? = nil,
        desiredRetention: Double? = nil,
        history: [Review] = []
    ) {
        self.note = note
        self.deck = deck
        self.homeDeck = homeDeck
        self.notetype = notetype
        self.template = template
        self.preset = preset
        self.added = added
        self.firstReview = firstReview
        self.latestReview = latestReview
        self.due = due
        self.position = position
        self.intervalDays = intervalDays
        self.ease = ease
        self.reviews = reviews
        self.lapses = lapses
        self.averageSeconds = averageSeconds
        self.totalSeconds = totalSeconds
        self.usesFSRS = usesFSRS
        self.memory = memory
        self.retrievability = retrievability
        self.desiredRetention = desiredRetention
        self.history = history
    }
}
