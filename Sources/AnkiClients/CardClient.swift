//
//  CardClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CardClient: Sendable {
    public var fetchByNote: @Sendable (_ noteId: NoteID) async throws -> [CardRecord]
    public var idsOfNotes: @Sendable (_ noteIds: [NoteID]) async throws -> [CardID]
    public var search: @Sendable (_ query: String) async throws -> [CardID]
    // Each of these is one step to undo, however many cards it covers.
    public var suspend: @Sendable (_ cardIds: [CardID]) async throws -> Void
    public var unsuspend: @Sendable (_ cardIds: [CardID]) async throws -> Void
    public var bury: @Sendable (_ cardIds: [CardID]) async throws -> Void
    public var flag: @Sendable (_ cardIds: [CardID], _ value: UInt32) async throws -> Void
    public var setDeck: @Sendable (_ cardIds: [CardID], _ deckId: DeckID) async throws -> Void
    public var resetToNew: @Sendable (_ cardId: CardID) async throws -> Void
    public var setDueDate: @Sendable (_ cardId: CardID, _ days: String) async throws -> Void
    public var undoLast: @Sendable () async throws -> Void
    public var getCardFlags: @Sendable (_ cardId: CardID) async throws -> UInt32
    public var hasUndoableAction: @Sendable () async throws -> Bool
    public var removeCards: @Sendable (_ cardIds: [CardID]) async throws -> Void
}

extension CardClient: TestDependencyKey {
    public static let testValue = CardClient()
}

extension DependencyValues {
    public var cardClient: CardClient {
        get { self[CardClient.self] }
        set { self[CardClient.self] = newValue }
    }
}
