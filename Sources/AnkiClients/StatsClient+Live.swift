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
            memoryTrial: { cards in
                try await backendOffload { try backend.invoke(.memoryTrial(of: cards)) }
            },
            engineDuel: { weights in
                try await backendOffload { try backend.invoke(.engineDuel(weights: weights.path)) }
            }
        )
    }()
}
