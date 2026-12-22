//
//  DeckDetailStats.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 16.05.2026.
//

import Foundation
import Theme
import AnkiKit
import AppCore
import UI

enum DeckDetailStats {
    struct Snapshot: Equatable {
        let insights: InsightsCardData
        let subtitle: String
    }

    static func project(graphs: GraphsSnapshot, isEmpty: Bool) -> Snapshot {
        Snapshot(
            insights: buildInsights(graphs: graphs),
            subtitle: buildSubtitle(graphs: graphs, isEmpty: isEmpty)
        )
    }

    // MARK: - Insights

    static func buildInsights(graphs: GraphsSnapshot) -> InsightsCardData {
        let month = graphs.trueRetention.month
        let passed = month.youngPassed + month.maturePassed
        let failed = month.youngFailed + month.matureFailed
        let total = passed + failed
        let retention: Int? = total > 0 ? Int((Double(passed) / Double(total) * 100).rounded()) : nil

        // Avg cards/day over the last 30 days (offsets -29 ... 0).
        var totalReviews = 0
        for offset in -29 ... 0 {
            guard let day = graphs.reviews.count[offset] else { continue }
            totalReviews += day.learn + day.relearn + day.young + day.mature + day.filtered
        }
        let avg: Int? = totalReviews > 0 ? Int((Double(totalReviews) / 30.0).rounded()) : nil

        let excl = graphs.cardCounts.excludingInactive
        let incl = graphs.cardCounts.includingInactive
        let mature = excl.mature > 0 ? excl.mature : incl.mature

        return InsightsCardData(
            retention30dPercent: retention,
            avgCardsPerDay: avg,
            matureCards: mature
        )
    }

    // MARK: - Subtitle

    static func buildSubtitle(graphs: GraphsSnapshot, isEmpty: Bool) -> String {
        if isEmpty {
            return L("No cards yet · Add some to start studying")
        }

        let reviews = graphs.reviews.count
        let streak = StreakCalculator.streak(reviews: reviews)
        let lastOffset = reviews.filter { $0.key <= 0 && $0.value.total > 0 }.keys.max()

        let lastStudied: String
        switch lastOffset {
        case nil: lastStudied = L("never")
        case .some(0): lastStudied = L("today")
        case .some(-1): lastStudied = L("yesterday")
        case .some(let off):
            let date = Calendar.current.date(byAdding: .day, value: off, to: Date()) ?? Date()
            lastStudied = date.formatted(.dateTime.month(.abbreviated).day())
        }

        if streak > 0 {
            return L("Last studied \(lastStudied) · \(streak)-day streak")
        } else if lastOffset != nil {
            return L("Last studied \(lastStudied)")
        } else {
            return L("No reviews yet")
        }
    }
}
