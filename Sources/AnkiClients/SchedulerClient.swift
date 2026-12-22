//
//  SchedulerClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
public struct SchedulerClient: Sendable {
    /// Full queue fetch including scheduling states and pre-computed next intervals.
    public var getQueuedCards: @Sendable (_ fetchLimit: Int32) async throws -> QueuedCardsResult
    /// Answer with scheduling states previously returned by getQueuedCards.
    public var answerReviewCard: @Sendable (_ cardId: CardID, _ rating: Rating, _ timeSpent: UInt32, _ states: ReviewSchedulingStates) async throws -> Void
}

extension SchedulerClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            getQueuedCards: { fetchLimit in
                var queue = try await backend.invoke(.getQueuedCards(fetchLimit: UInt32(clamping: max(0, fetchLimit))))
                if let head = queue.cards.first,
                   let labels = try? await backend.invoke(.describeNextStates(head.states)),
                   labels.count == Rating.allCases.count,
                   labels.values.allSatisfy({ !$0.isEmpty }) {
                    queue.cards[0].nextIntervals = labels
                }
                return queue
            },
            answerReviewCard: { cardId, rating, timeSpent, states in
                try await backend.invoke(.answerReviewCard(
                    cardId: cardId, rating: rating, timeSpentMs: timeSpent, states: states
                ))
            }
        )
    }()
}

extension SchedulerClient: TestDependencyKey {
    public static let testValue = SchedulerClient()
}

extension DependencyValues {
    public var schedulerClient: SchedulerClient {
        get { self[SchedulerClient.self] }
        set { self[SchedulerClient.self] = newValue }
    }
}
