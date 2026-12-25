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

    public let perCard: PerCard
    /// Studied so far today.
    public let secondsToday: Double

    /// Without numbers it is the pace of a typical user, where everyone starts.
    public init(perCard: PerCard = .init(new: 40, learning: 25, review: 25), secondsToday: Double = 0) {
        self.perCard = perCard
        self.secondsToday = secondsToday
    }

    /// Whole minutes for these cards; at least one when there are any.
    public func minutes(for counts: DeckCounts) -> Int {
        let seconds = Double(counts.newCount) * perCard.new + Double(counts.learnCount) * perCard.learning
            + Double(counts.reviewCount) * perCard.review
        return seconds > 0 ? max(1, Int((seconds / 60).rounded())) : 0
    }
}
