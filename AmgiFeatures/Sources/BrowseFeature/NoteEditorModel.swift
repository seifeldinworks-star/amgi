//
//  NoteEditorModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import OSLog
import AppCore
import AppShared
import AnkiBackend
import AnkiKit
import AnkiClients
import AnkiServices
import Dependencies
import SwiftUI
import Theme

/// Field/tag state + load/save logic for editing an existing note. The View
/// owns the toolbar and the "Saved" toast; the model owns notetype lookup,
/// field unpacking, and the note write so the form stays testable.
@Observable
@MainActor
final class NoteEditorModel {
    var fieldNames: [String] = []
    var draft = NoteDraft()
    var isSaving = false
    var saveError: String?

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService
    @ObservationIgnored private let note: NoteRecord
    @ObservationIgnored private var saved = NoteDraft()

    var hasUnsavedChanges: Bool {
        draft != saved
    }

    init(note: NoteRecord) {
        self.note = note
    }

    func loadNote() async {
        do {
            let service = notetypesService
            let mid = note.mid
            let notetype = try await backendOffload { try service.getNotetype(mid) }
            fieldNames = notetype.fieldNames
        } catch {
            Log.browse.error("Error loading notetype: \(error)")
        }

        let missing = max(0, fieldNames.count - note.fields.count)
        draft = NoteDraft(
            fields: note.fields + Array(repeating: "", count: missing),
            tags: note.tags.trimmingCharacters(in: .whitespaces)
        )
        saved = draft
    }

    /// Persist the edited fields/tags. Returns whether the write succeeded;
    /// on failure `saveError` carries the reason.
    func save() async -> Bool {
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        let submitted = draft
        var updatedNote = note
        updatedNote.fields = submitted.fields
        updatedNote.tags = " \(submitted.tags) "

        do {
            try await noteClient.save(updatedNote)
            saved = submitted
            Task { await WordSpotlightController.shared.refresh() }
            return true
        } catch {
            saveError = L("Failed to save note: \(error.localizedDescription)")
            return false
        }
    }
}
