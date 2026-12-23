//
//  DeckClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct DeckClient: Sendable {
    public var fetchAll: @Sendable () async throws -> [DeckInfo]
    public var fetchTree: @Sendable () async throws -> [DeckTreeNode]
    public var countsForDeck: @Sendable (_ deckId: DeckID) async throws -> DeckCounts
    /// The deck chosen last.
    public var fetchCurrent: @Sendable () async throws -> DeckInfo
    public var setCurrent: @Sendable (_ deckId: DeckID) async throws -> Void
    public var create: @Sendable (_ name: String) async throws -> DeckID
    public var rename: @Sendable (_ deckId: DeckID, _ name: String) async throws -> Void
    public var delete: @Sendable (_ deckId: DeckID) async throws -> Void
    public var rebuildFilteredDeck: @Sendable (_ deckId: DeckID) async throws -> Int
    public var emptyFilteredDeck: @Sendable (_ deckId: DeckID) async throws -> Void
    /// Puts these cards into the filtered deck of that name, which is made when
    /// there is none, and returns it. Suspended cards stay out.
    public var fillFilteredDeck: @Sendable (
        _ name: String, _ cards: [CardID], _ order: FilteredSearch.Order
    ) async throws -> DeckID
    /// The same for the cards a search finds.
    public var buildFilteredDeck: @Sendable (_ name: String, _ cards: FilteredSearch) async throws -> DeckID
    /// Gives a deck its own daily limit of new cards, and raises the limits of
    /// the decks below it that would hold it back.
    public var setNewLimit: @Sendable (_ deckId: DeckID, _ limit: Int) async throws -> Void
    /// Raises today's new/review limits for a deck by the given deltas —
    /// Anki's "custom study → increase today's limit".
    public var extendLimits: @Sendable (_ deckId: DeckID, _ newDelta: Int32, _ reviewDelta: Int32) async throws -> Void
    public var fetchDeckConfigContext: @Sendable (_ deckId: DeckID) async throws -> DeckConfigsForUpdate
    public var getDeckConfig: @Sendable (_ deckId: DeckID) async throws -> DeckConfig
    /// Saves the options screen, and with mode `.computeAllParams` also
    /// optimizes the FSRS weights of every preset.
    public var updateDeckConfigs: @Sendable (_ request: UpdateDeckConfigsRequest) async throws -> Void
    public var computeFsrsParams: @Sendable (_ request: FsrsOptimizeRequest) async throws -> FsrsOptimizeResult
    /// Asks a running optimization, of one preset or of all, to stop. It then
    /// throws `CancellationError`.
    public var stopOptimizing: @Sendable () throws -> Void
    public var simulateFsrsReview: @Sendable (_ request: FsrsSimulationRequest) async throws -> FsrsReviewSimulation
    public var simulateFsrsWorkload: @Sendable (_ request: FsrsSimulationRequest) async throws -> FsrsWorkloadSimulation
    /// Switches the deck to an existing preset. The supplied config keeps its
    /// id so the backend reuses the row instead of creating a new one.
    public var selectDeckPreset: @Sendable (_ deckId: DeckID, _ config: DeckConfig, _ applyToChildren: Bool) async throws -> Void
    /// Creates a new preset (id reset to 0) and selects it for the deck.
    public var createDeckPreset: @Sendable (_ deckId: DeckID, _ baseConfig: DeckConfig, _ name: String, _ applyToChildren: Bool) async throws -> Void
    /// Deletes a preset and switches the deck to a fallback preset in one call.
    public var deleteDeckPreset: @Sendable (_ deckId: DeckID, _ removingConfigId: DeckConfigID, _ fallbackConfig: DeckConfig, _ applyToChildren: Bool) async throws -> Void
}

extension DeckClient: TestDependencyKey {
    public static let testValue = DeckClient()
}

extension DependencyValues {
    public var deckClient: DeckClient {
        get { self[DeckClient.self] }
        set { self[DeckClient.self] = newValue }
    }
}
