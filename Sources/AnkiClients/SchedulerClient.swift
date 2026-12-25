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
/// Every card that is shown and answered goes through here. RWKV sets the next
/// dates where it is proven to be better at it, and FSRS in every other case.
public struct SchedulerClient: Sendable {
    /// Gets RWKV ready to set dates, if the user has it. Until this is done
    /// FSRS sets them. After a sync and on a new day it has to prove itself again.
    /// It goes through all answers the first time, which takes seconds, and later
    /// only through the new ones. Nothing else waits for it.
    public var prepareDates: @Sendable () async throws -> Void
    /// Full queue fetch including scheduling states and pre-computed next intervals.
    public var getQueuedCards: @Sendable (_ fetchLimit: Int32) async throws -> QueuedCardsResult
    /// The time to the next date for each button after this long on the card.
    /// Nil when the time makes no difference.
    public var nextIntervals: @Sendable (_ cardId: CardID, _ timeSpent: UInt32) async -> [Rating: String]? = { _, _ in nil }
    /// Answer with scheduling states previously returned by getQueuedCards.
    public var answerReviewCard: @Sendable (_ cardId: CardID, _ rating: Rating, _ timeSpent: UInt32, _ states: ReviewSchedulingStates) async throws -> Void
}

extension SchedulerClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        @Dependency(\.rwkvWeightsClient) var weights

        /// Nil while FSRS sets the date, also when RWKV fails: no card waits for it.
        @Sendable func rwkvStates(_ cardId: CardID, timeSpent: UInt32?) async -> ReviewSchedulingStates? {
            guard let file = weights.file() else { return nil }
            return try? await backend.invoke(
                .rwkvStates(weights: file.path, cardId: cardId, timeSpentMs: timeSpent)
            )
        }

        @Sendable func labels(_ states: ReviewSchedulingStates) async -> [Rating: String]? {
            guard let labels = try? await backend.invoke(.describeNextStates(states)),
                  labels.count == Rating.allCases.count,
                  labels.values.allSatisfy({ !$0.isEmpty }) else { return nil }
            return labels
        }

        return Self(
            prepareDates: {
                let engine = RwkvEngine(backend: backend)
                guard let file = weights.file() else { return engine.forget() }
                try await engine.run { .startRwkv(weights: file.path, memory: $0) }
            },
            getQueuedCards: { fetchLimit in
                var queue = try await backend.invoke(.getQueuedCards(fetchLimit: UInt32(clamping: max(0, fetchLimit))))
                if let head = queue.cards.first {
                    let states = await rwkvStates(head.card.id, timeSpent: nil) ?? head.states
                    if let labels = await labels(states) { queue.cards[0].nextIntervals = labels }
                }
                return queue
            },
            nextIntervals: { cardId, timeSpent in
                guard let states = await rwkvStates(cardId, timeSpent: timeSpent) else { return nil }
                return await labels(states)
            },
            answerReviewCard: { cardId, rating, timeSpent, states in
                let states = await rwkvStates(cardId, timeSpent: timeSpent) ?? states
                try await backend.invoke(.answerReviewCard(
                    cardId: cardId, rating: rating, timeSpentMs: timeSpent, states: states
                ))
            }
        )
    }()
}

extension SchedulerClient: TestDependencyKey {
    /// FSRS sets the dates unless a test says otherwise.
    public static let testValue: Self = {
        var client = Self()
        client.nextIntervals = { _, _ in nil }
        return client
    }()
}

extension DependencyValues {
    public var schedulerClient: SchedulerClient {
        get { self[SchedulerClient.self] }
        set { self[SchedulerClient.self] = newValue }
    }
}
