//
//  StatsClient+Live.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import Dependencies
import Foundation

extension StatsClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        @Dependency(\.rwkvWeightsClient) var weights

        return Self(
            cardInfo: { cardId in
                try await backendOffload { try backend.invoke(.cardInfo(cardId)) }
            },
            fetchGraphs: { search, days in
                try await backendOffload { try backend.invoke(.graphs(search: search, days: days)) }
            },
            studyData: {
                try await backendOffload { try backend.invoke(.studyData) }
            },
            studyPace: {
                try await backendOffload { try backend.invoke(.studyPace) }
            },
            finishDeck: { deckId, newCards, startedToday, limit in
                try await backendOffload {
                    try backend.invoke(
                        .finishDeck(deckId, newCards: newCards, startedToday: startedToday, limit: limit)
                    )
                }
            },
            streak: { totals, freezes in
                try await backendOffload { try backend.invoke(.streak(totals: totals, freezes: freezes)) }
            },
            memoryTrial: { cards in
                try await backendOffload { try backend.invoke(.memoryTrial(of: cards)) }
            },
            engineDuel: { weights in
                try await RwkvEngine(backend: backend).run { .engineDuel(weights: weights.path, memory: $0) }
            },
            rwkvCard: { cardId in
                guard let file = weights.file() else { return nil }
                return try? await backend.invoke(.rwkvCard(weights: file.path, cardId: cardId))
            },
            rwkvFading: { cardIds in
                guard let file = weights.file() else { return [] }
                return (try? await backend.invoke(.rwkvFading(weights: file.path, cardIds: cardIds))) ?? []
            }
        )
    }()
}
