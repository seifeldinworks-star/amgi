//
//  StatsClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import AnkiKit
public import Dependencies
import DependenciesMacros
public import Foundation

@DependencyClient
public struct StatsClient: Sendable {
    /// One card's numbers and all its answers.
    public var cardInfo: @Sendable (_ cardId: CardID) async throws -> CardInfo
    public var fetchGraphs: @Sendable (_ search: String, _ days: Int) async throws -> GraphsSnapshot
    /// The whole collection, for the medical statistics.
    public var studyData: @Sendable () async throws -> StudyData
    /// How long the user's cards take, and how long they studied today.
    public var studyPace: @Sendable () async throws -> StudyPace
    /// Whether systems and topics would help FSRS, tested on past answers.
    public var memoryTrial: @Sendable (_ cards: [MemoryTrial.Card]) async throws -> MemoryTrial
    /// Whether the RWKV network in this file predicts past answers better than
    /// FSRS, and what it then expects of each card.
    public var engineDuel: @Sendable (_ weights: URL) async throws -> EngineDuel
}

extension StatsClient: TestDependencyKey {
    public static let testValue = StatsClient()
}

extension DependencyValues {
    public var statsClient: StatsClient {
        get { self[StatsClient.self] }
        set { self[StatsClient.self] = newValue }
    }
}
