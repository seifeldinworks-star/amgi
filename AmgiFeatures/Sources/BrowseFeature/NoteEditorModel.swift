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
    var fieldValues: [String] = []
    var tags: String = ""
    var isSaving = false
    var saveError: String?

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService
    @ObservationIgnored private let note: NoteRecord
    @ObservationIgnored private var savedFieldValues: [String] = []
    @ObservationIgnored private var savedTags: String = ""

    var hasUnsavedChanges: Bool {
        fieldValues != savedFieldValues || tags != savedTags
    }

    init(note: NoteRecord) {
        self.note = note
    }

    /// Positional projection into `fieldValues`, read through `@Bindable` as
    /// `$model[fieldAt: index]`. A subscript rather than a
    /// `Binding(get:set:)`-returning method so the field editors get a stable
    /// binding instead of a freshly-allocated closure pair on every body pass.
    subscript(fieldAt index: Int) -> String {
        get { index < fieldValues.count ? fieldValues[index] : "" }
        set { if index < fieldValues.count { fieldValues[index] = newValue } }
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

        fieldValues = note.flds
            .split(separator: "\u{1f}", omittingEmptySubsequences: false)
            .map(String.init)
        while fieldValues.count < fieldNames.count { fieldValues.append("") }
        tags = note.tags.trimmingCharacters(in: .whitespaces)
        savedFieldValues = fieldValues
        savedTags = tags
    }

    /// Persist the edited fields/tags. Returns whether the write succeeded;
    /// on failure `saveError` carries the reason.
    func save() async -> Bool {
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        // The engine derives the sort field and checksum from the fields.
        var updatedNote = note
        updatedNote.flds = fieldValues.joined(separator: "\u{1f}")
        updatedNote.tags = " \(tags) "
        let submitted = (fieldValues, tags)

        do {
            try await noteClient.save(updatedNote)
            (savedFieldValues, savedTags) = submitted
            Task { await WordSpotlightController.shared.refresh() }
            return true
        } catch {
            saveError = L("Failed to save note: \(error.localizedDescription)")
            return false
        }
    }
}
