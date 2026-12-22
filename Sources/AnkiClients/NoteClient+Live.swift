//
//  NoteClient+Live.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AnkiBackend
import AnkiKit
import AnkiProtoBridge
public import Dependencies

extension NoteClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend

        return Self(
            fetch: { noteId in
                try await backend.invoke(.getNote(id: noteId))
            },
            fetchAll: { noteIds in
                try await backendOffload { noteIds.compactMap { try? backend.invoke(.getNote(id: $0)) } }
            },
            search: { query, order in
                try await backend.invoke(.searchNoteIds(query: query, order: order))
            },
            defaultsForAdding: { deckId in
                try await backendOffload {
                    if let deckId { try backend.invoke(.setCurrentDeck(deckId: deckId)) }
                    return try backend.invoke(.defaultsForAdding)
                }
            },
            add: { notetypeId, fields, tags, deckId in
                try await backendOffload {
                    var template = try backend.invoke(.newNote(notetypeId: notetypeId))
                    template.fields = fields
                    template.tags = tags
                    try backend.invoke(.addNote(template: template, deckId: deckId))
                }
            },
            save: { note in
                try await backend.invoke(.updateNote(note))
            },
            delete: { noteIds in
                try await backend.invoke(.removeNotes(ids: noteIds))
            },
            findDuplicates: {
                try await backend.invoke(.findDuplicates)
            },
            fieldNamesForNotes: { noteIds in
                try await backend.invoke(.fieldNamesForNotes(noteIds: noteIds))
            },
            findAndReplace: { noteIds, search, replacement, regex, matchCase, fieldName in
                try await backend.invoke(.findAndReplace(
                    noteIds: noteIds, search: search, replacement: replacement,
                    regex: regex, matchCase: matchCase, fieldName: fieldName
                ))
            }
        )
    }()
}
