//
//  StatsClient+Preview.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 13.05.2026.
//

#if DEBUG
import AnkiKit
import Dependencies

extension StatsClient {
    /// Deterministic in-memory client used by SwiftUI `#Preview` blocks.
    /// Returns a fully-populated `GraphsSnapshot` so every chart renders.
    public static let previewValue = StatsClient(
        cardInfo: { _ in .sample },
        fetchGraphs: { _, _ in
            GraphsSnapshot.sample
        },
        studyData: { StudyData() },
        studyPace: { StudyPace(perCard: .init(new: 45, learning: 25, review: 15), secondsToday: 600) },
        engineDuel: { _ in
            EngineDuel(
                predictions: 14_598, days: 161,
                known: .init(
                    gain: .init(share: 0.082, low: 0.071, high: 0.093), periods: [0.064, 0.071, 0.09, 0.085, 0.099],
                    checks: .init(isEnough: true, isBetter: true, isSteady: true, isCurrent: true), verdict: .passed
                ),
                dates: .init(
                    gain: .init(share: 0.06, low: 0.049, high: 0.071), periods: [0.041, 0.058, 0.07, 0.061, 0.068],
                    checks: .init(isEnough: true, isBetter: true, isSteady: true, isCurrent: true), verdict: .passed
                ),
                comingBack: .init(answers: 412, recalled: 0.71, fsrs: 0.86, rwkv: 0.73),
                sure: .init(answers: 200, recalled: 0.965, holds: true)
            )
        }
    )
}
#endif
