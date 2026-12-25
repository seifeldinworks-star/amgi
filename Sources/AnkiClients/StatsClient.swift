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
    /// How long a deck with its subdecks takes until its last new card.
    /// `newCards` leaves out the suspended ones; `limit` is that of one day.
    public var finishDeck: @Sendable (
        _ deckId: DeckID, _ newCards: Int, _ startedToday: Int, _ limit: Int
    ) async throws -> DeckFinish
    /// The days in a row, from the answers of each day; 0 is today, -1
    /// yesterday. With `freezes` one missed day a week is forgiven.
    public var streak: @Sendable (_ totals: [Int: Int], _ freezes: Bool) async throws -> DayStreak
    /// Whether systems and topics would help FSRS, tested on past answers.
    public var memoryTrial: @Sendable (_ cards: [MemoryTrial.Card]) async throws -> MemoryTrial
    /// Whether the RWKV network in this file predicts past answers better than
    /// FSRS, and what it then expects of each card.
    public var engineDuel: @Sendable (_ weights: URL) async throws -> EngineDuel
    /// What RWKV knows about a card. Nil while FSRS does its work.
    public var rwkvCard: @Sendable (_ cardId: CardID) async -> RwkvCard? = { _ in nil }
    /// How fast a weak, a usual and a strong one of these cards fade by RWKV.
    /// Empty while FSRS sets the dates.
    public var rwkvFading: @Sendable (_ cardIds: [CardID]) async -> [ForgettingCurve] = { _ in [] }
}

extension StatsClient: TestDependencyKey {
    /// FSRS does everything and nobody has a streak, unless a test says otherwise.
    public static let testValue: Self = {
        var client = Self()
        client.streak = { _, _ in DayStreak() }
        client.rwkvCard = { _ in nil }
        client.rwkvFading = { _ in [] }
        return client
    }()
}

extension DependencyValues {
    public var statsClient: StatsClient {
        get { self[StatsClient.self] }
        set { self[StatsClient.self] = newValue }
    }
}
