//
//  StudyPace.swift
//  AnkiKit
//

/// How long the user's cards take, from the time that really passed between
/// their answers. The latest study days count most. How it is measured is in
/// `times.rs`.
public struct StudyPace: Equatable, Sendable {
    /// Seconds for one card on one day, with every answer it needs.
    public struct PerCard: Equatable, Sendable {
        public let new: Double
        public let learning: Double
        public let review: Double

        public init(new: Double, learning: Double, review: Double) {
            self.new = new
            self.learning = learning
            self.review = review
        }
    }

    /// Nil while there are too few answers to tell.
    public let perCard: PerCard?
    /// Studied so far today.
    public let secondsToday: Double

    public init(perCard: PerCard? = nil, secondsToday: Double = 0) {
        self.perCard = perCard
        self.secondsToday = secondsToday
    }

    /// Whole minutes for these cards; at least one when there are any.
    public func minutes(for counts: DeckCounts) -> Int? {
        guard let perCard else { return nil }
        guard counts.total > 0 else { return 0 }
        let seconds = Double(counts.newCount) * perCard.new + Double(counts.learnCount) * perCard.learning
            + Double(counts.reviewCount) * perCard.review
        return max(1, Int((seconds / 60).rounded()))
    }
}
