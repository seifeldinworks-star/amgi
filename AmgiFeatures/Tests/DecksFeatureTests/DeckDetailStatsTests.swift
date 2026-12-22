//
//  DeckDetailStatsTests.swift
//  DecksFeatureTests
//

import AnkiKit
@testable import DecksFeature
import Testing

@Suite("Line under the deck name")
struct DeckDetailStatsTests {
    private func subtitle(reviewedDays: ClosedRange<Int>) -> String {
        let count = Dictionary(uniqueKeysWithValues: reviewedDays.map { ($0, ReviewCountsAndTimes.Reviews(young: 3)) })
        return DeckDetailStats.buildSubtitle(
            graphs: GraphsSnapshot(reviews: ReviewCountsAndTimes(count: count)), isEmpty: false
        )
    }

    @Test("a long streak is counted in full")
    func longStreak() {
        #expect(subtitle(reviewedDays: -300...0).contains("301"))
        #expect(subtitle(reviewedDays: -300...(-1)).contains("300"))
    }

    @Test("a deck last studied months ago is not shown as never reviewed")
    func oldReviews() {
        #expect(subtitle(reviewedDays: -100...(-90)) != DeckDetailStats.buildSubtitle(graphs: GraphsSnapshot(), isEmpty: false))
    }
}
