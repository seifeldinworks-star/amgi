//
//  StatsClient+Preview.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 13.05.2026.
//

#if DEBUG
public import AnkiKit
import Dependencies

extension ForgettingCurve {
    public static func sample(lasts: Double, span: Double = 54) -> Self {
        Self(lasts: lasts, span: span, recall: (0...40).map { 1 / (1 + day($0, of: 40, span: span) / lasts / 9) })
    }
}

extension RwkvCard {
    public static let sample = Self(recall: 0.87, curve: .sample(lasts: 18, span: 60), since: 31, dateBy: .rwkv)
}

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
        finishDeck: { _, newCards, _, limit in
            let days = newCards / max(1, limit) + 1
            return DeckFinish(
                plans: (1...7).map { .init(days: days * 7 / $0, seconds: Double(newCards) * (170 - 5 * Double($0))) },
                usualDays: 5, likely: 0.7...1.3, isSettled: true
            )
        },
        streak: { _, _ in DayStreak(days: 36, frozen: [-3]) },
        memoryTrial: { _ in
            MemoryTrial(
                predictions: 14_598, days: 161, gain: .init(share: 0.012, low: 0.009, high: 0.016),
                gainFromGroups: .init(share: 0.009, low: 0.005, high: 0.012),
                weakest: .init(answers: 6250, recalled: 0.767, fsrs: 0.81, layers: 0.768),
                checks: .init(isEnough: true, isBetter: true, isSteady: true, isFromGroups: true), verdict: .passed,
                systems: [.init(lasting: 0.62, isClear: true), .init(lasting: 0.97, isClear: false)]
            )
        },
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
                sure: .init(answers: 200, recalled: 0.965, holds: true),
                promises: .init(
                    fsrs: [
                        .init(answers: 410, promised: 0.4, recalled: 0.31), .init(answers: 1_210, promised: 0.62, recalled: 0.55),
                        .init(answers: 1_840, promised: 0.76, recalled: 0.7), .init(answers: 4_020, promised: 0.86, recalled: 0.82),
                        .init(answers: 7_118, promised: 0.95, recalled: 0.93),
                    ],
                    rwkv: [
                        .init(answers: 620, promised: 0.41, recalled: 0.4), .init(answers: 1_390, promised: 0.61, recalled: 0.6),
                        .init(answers: 1_720, promised: 0.75, recalled: 0.76), .init(answers: 3_840, promised: 0.86, recalled: 0.85),
                        .init(answers: 7_028, promised: 0.95, recalled: 0.96),
                    ]
                )
            )
        },
        rwkvCard: { _ in .sample },
        rwkvFading: { _ in [.sample(lasts: 5), .sample(lasts: 18), .sample(lasts: 60)] }
    )
}
#endif
