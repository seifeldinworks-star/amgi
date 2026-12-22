//
//  NoteClient+Live.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AnkiBackend
import AnkiKit
import AnkiServices
public import Dependencies
import DependenciesMacros

extension NoteClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.notesService) var notes

        return Self(
            fetch: { noteId in
                try await backendOffload { try notes.getNote(noteId) }
            },
            fetchAll: { noteIds in
                try await backendOffload { noteIds.compactMap { try? notes.getNote($0) } }
            },
            search: { query, order in
                try await backendOffload { try notes.sortedNoteIds(query, order) }
            },
            save: { note in
                try await backendOffload { try notes.saveNote(note) }
            },
            delete: { noteIds in
                try await backendOffload { try notes.deleteNotes(noteIds) }
            },
            findDuplicates: {
                try await backendOffload { try notes.findDuplicates() }
            },
            fieldNamesForNotes: { noteIDs in
                try await backendOffload { try notes.fieldNamesForNotes(noteIDs) }
            },
            findAndReplace: { noteIDs, search, replacement, regex, matchCase, fieldName in
                try await backendOffload {
                    try notes.findAndReplace(noteIDs, search, replacement, regex, matchCase, fieldName)
                }
            }
        )
    }()
}
