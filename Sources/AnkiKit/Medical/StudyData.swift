//
//  StudyData.swift
//  AnkiKit
//

/// Every note, card and answer of the collection, with only what the medical
/// statistics count.
public struct StudyData: Equatable, Sendable {
    public struct Note: Equatable, Sendable {
        public let id: NoteID
        /// Places in `tags`.
        public let tags: ArraySlice<Int>

        public init(id: NoteID, tags: ArraySlice<Int>) {
            self.id = id
            self.tags = tags
        }
    }

    /// What the options of a deck ask for.
    public struct DeckOptions: Equatable, Sendable {
        /// Cards a day.
        public let newLimit: Int
        public let reviewLimit: Int
        /// How likely a card should still be remembered when it comes back.
        public let desiredRetention: Double

        public init(newLimit: Int = .max, reviewLimit: Int = .max, desiredRetention: Double = 0.9) {
            self.newLimit = newLimit
            self.reviewLimit = reviewLimit
            self.desiredRetention = desiredRetention
        }
    }

    public struct Card: Equatable, Sendable {
        public let id: CardID
        /// Places in `notes` and `decks`.
        public let note: Int
        public let deck: Int
        /// Seen at least once.
        public let isStarted: Bool
        public let isSuspended: Bool
        public let isDue: Bool
        public let interval: Int
        public let lapses: Int
        /// The chance that it is remembered now; nil when nobody can tell.
        public let recall: Double?

        public init(
            id: CardID, note: Int, deck: Int = 0, isStarted: Bool = true, isSuspended: Bool = false,
            isDue: Bool = false, interval: Int = 0, lapses: Int = 0, recall: Double? = nil
        ) {
            self.id = id
            self.note = note
            self.deck = deck
            self.isStarted = isStarted
            self.isSuspended = isSuspended
            self.isDue = isDue
            self.interval = interval
            self.lapses = lapses
            self.recall = recall
        }
    }

    public struct Review: Equatable, Sendable {
        /// The place in `cards`.
        public let card: Int
        /// 0 is today.
        public let daysAgo: Int
        public let isCorrect: Bool
        /// Whether at least a day had passed, so that the answer shows what was
        /// remembered. Anki's true retention counts the same answers.
        public let isTest: Bool
        public let seconds: Double

        public init(card: Int, daysAgo: Int, isCorrect: Bool, isTest: Bool = true, seconds: Double = 0) {
            self.card = card
            self.daysAgo = daysAgo
            self.isCorrect = isCorrect
            self.isTest = isTest
            self.seconds = seconds
        }
    }

    public var tags: [String]
    public var decks: [String]
    /// By the places of the decks.
    public var options: [Int: DeckOptions]
    public var notes: [Note]
    public var cards: [Card]
    public var reviews: [Review]

    public init(
        tags: [String] = [], decks: [String] = [], options: [Int: DeckOptions] = [:],
        notes: [Note] = [], cards: [Card] = [], reviews: [Review] = []
    ) {
        self.tags = tags
        self.decks = decks
        self.options = options
        self.notes = notes
        self.cards = cards
        self.reviews = reviews
    }
}
