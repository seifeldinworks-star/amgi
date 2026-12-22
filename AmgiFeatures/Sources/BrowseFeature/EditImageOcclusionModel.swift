//
//  EditImageOcclusionModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

#if canImport(UIKit)
import AnkiKit
import AnkiClients
import Dependencies
import Foundation
import UIKit

/// Load/save state for editing an existing image-occlusion note. The View
/// owns the modal chrome; the model owns the
/// note fetch, occlusion-string parsing, and the update write.
@Observable
@MainActor
final class EditImageOcclusionModel {
    var isLoading = true
    var loadError: String?
    var uiImage: UIImage?
    var draft = OcclusionDraft()
    var isSaving = false
    var saveError: String?

    @ObservationIgnored @Dependency(\.imageOcclusionClient) private var client
    @ObservationIgnored private let noteId: NoteID

    @ObservationIgnored private var baseline: OcclusionDraft?

    init(noteId: NoteID) {
        self.noteId = noteId
    }

    var hasUnsavedChanges: Bool {
        baseline.map { $0 != draft } ?? false
    }

    var canSave: Bool {
        !isLoading && draft.makesCards && !isSaving
    }

    func loadNote() async {
        isLoading = true
        loadError = nil
        do {
            let data = try await client.getNote(noteId)

            if let img = UIImage(data: data.imageData) {
                uiImage = img
            }

            draft = OcclusionDraft(
                masks: parseMasks(from: data.occlusions),
                header: data.header,
                backExtra: data.backExtra,
                tagsText: data.tags.joined(separator: " ")
            )
            baseline = draft
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    /// Persist the edited occlusions/fields/tags. Returns whether the write
    /// succeeded; on failure `saveError` carries the reason.
    func save() async -> Bool {
        guard draft.makesCards else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        let submitted = draft
        do {
            try await client.updateNote(
                noteId, submitted.occlusions, submitted.header, submitted.backExtra, submitted.tags
            )
            baseline = submitted
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }
}
#endif
