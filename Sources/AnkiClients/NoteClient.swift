//
//  NoteClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct NoteClient: Sendable {
    public var fetch: @Sendable (_ noteId: NoteID) async throws -> NoteRecord?
    /// The notes that still exist, in the order asked for.
    public var fetchAll: @Sendable (_ noteIds: [NoteID]) async throws -> [NoteRecord]
    /// The ids of every match, unsorted without an `order`. Load the notes in pages with `fetchAll`.
    public var search: @Sendable (_ query: String, _ order: NoteSortOrder?) async throws -> [NoteID]
    /// What a new note starts with: the note type last used in the deck, or
    /// the last one used at all. A `deckId` becomes the current deck, as it
    /// does when a deck is picked in Anki.
    public var defaultsForAdding: @Sendable (_ deckId: DeckID?) async throws -> AddingDefaults
    /// Adds a note of this type. `fields` are in the order of the type.
    public var add: @Sendable (
        _ notetypeId: NotetypeID, _ fields: [String], _ tags: [String], _ deckId: DeckID
    ) async throws -> Void
    public var save: @Sendable (_ note: NoteRecord) async throws -> Void
    public var delete: @Sendable (_ noteIds: [NoteID]) async throws -> Void
    public var findDuplicates: @Sendable () async throws -> [DuplicateGroup]
    public var fieldNamesForNotes: @Sendable (_ noteIDs: [NoteID]) async throws -> [String]
    // Empty `noteIDs` replaces across the whole collection; empty `fieldName` means every field.
    public var findAndReplace: @Sendable (
        _ noteIDs: [NoteID], _ search: String, _ replacement: String,
        _ regex: Bool, _ matchCase: Bool, _ fieldName: String
    ) async throws -> Int
}

extension NoteClient: TestDependencyKey {
    public static let testValue = NoteClient()
}

extension DependencyValues {
    public var noteClient: NoteClient {
        get { self[NoteClient.self] }
        set { self[NoteClient.self] = newValue }
    }
}
