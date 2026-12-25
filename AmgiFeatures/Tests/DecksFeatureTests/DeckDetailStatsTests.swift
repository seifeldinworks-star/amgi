//
//  DeckDetailStatsTests.swift
//  DecksFeatureTests
//

import AnkiKit
@testable import DecksFeature
import Testing

@Suite("Line under the deck name")
struct DeckDetailStatsTests {
    private func subtitle(reviewedDays: ClosedRange<Int>, streak: Int = 0) -> String {
        let count = Dictionary(uniqueKeysWithValues: reviewedDays.map { ($0, ReviewCountsAndTimes.Reviews(young: 3)) })
        return DeckDetailStats.buildSubtitle(
            graphs: GraphsSnapshot(reviews: ReviewCountsAndTimes(count: count)), streak: streak, isEmpty: false
        )
    }

    @Test("a streak is named only when there is one")
    func streak() {
        #expect(subtitle(reviewedDays: -300...0, streak: 301).contains("301"))
        #expect(!subtitle(reviewedDays: -9...(-9)).contains("0-day"))
    }

    @Test("a deck last studied months ago is not shown as never reviewed")
    func oldReviews() {
        #expect(subtitle(reviewedDays: -100...(-90)) != DeckDetailStats.buildSubtitle(graphs: GraphsSnapshot(), streak: 0, isEmpty: false))
    }
}
