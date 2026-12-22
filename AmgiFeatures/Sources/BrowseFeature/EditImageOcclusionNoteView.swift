//
//  EditImageOcclusionNoteView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

#if canImport(UIKit)
import SwiftUI
import AnkiKit
import Theme
import UI

// MARK: - EditImageOcclusionNoteView

/// Edit Image Occlusion container: owns the toolbar and drives an
/// `EditImageOcclusionModel` for the note fetch + update. The form is
/// `EditImageOcclusionContent`, bound to the model.
struct EditImageOcclusionNoteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: EditImageOcclusionModel

    let onSave: () -> Void

    init(noteId: NoteID, onSave: @escaping () -> Void) {
        _model = State(initialValue: EditImageOcclusionModel(noteId: noteId))
        self.onSave = onSave
    }

    var body: some View {
        EditImageOcclusionContent(model: model)
            .toolbarVisibility(.hidden, for: .tabBar)
            .navigationTitle(L("Edit Image Occlusion"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        Task {
                            if await model.save() {
                                onSave()
                                dismiss()
                            }
                        }
                    }
                    .disabled(!model.canSave)
                    .overlay { if model.isSaving { ProgressView().scaleEffect(0.7) } }
                }
            }
            .confirmsDiscardingChanges(model.hasUnsavedChanges)
            .task { await model.loadNote() }
    }
}

// MARK: - EditImageOcclusionContent

/// The Edit Image Occlusion form: loading/error states, the mask summary,
/// and the content + tags fields. Bound to an `EditImageOcclusionModel`;
/// owns no I/O, so it renders in a `#Preview` from a seeded model.
struct EditImageOcclusionContent: View {
    @Bindable var model: EditImageOcclusionModel

    @Environment(\.palette) private var palette

    var body: some View {
        if model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = model.loadError {
            AmgiStatusMessageView(
                title: L("Error"),
                message: err,
                systemImage: "exclamationmark.triangle",
                tone: .warning
            )
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            OcclusionFormSections(image: model.uiImage, draft: $model.draft, errorMessage: model.saveError)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    // The loaded-without-image state — seeded content/tags, no UIImage so the
    // mask section stays hidden. Renders without a backend.
    let model = EditImageOcclusionModel(noteId: NoteID(1))
    model.isLoading = false
    model.draft.header = "Diagram of the heart"
    model.draft.backExtra = "The left ventricle pumps oxygenated blood to the body."
    model.draft.tagsText = "anatomy biology"
    return NavigationStack {
        EditImageOcclusionContent(model: model)
            .navigationTitle("Edit Image Occlusion")
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
#endif
