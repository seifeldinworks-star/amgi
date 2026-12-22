//
//  AddImageOcclusionNoteView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

#if canImport(UIKit)
import SwiftUI
import PhotosUI
import Theme
import UI
import AnkiKit

// MARK: - AddImageOcclusionNoteView

/// Add Image Occlusion container: owns the modal chrome, the photo picker
/// selection, and drives an `AddImageOcclusionModel` for deck loading and
/// the note write. The form is
/// `AddImageOcclusionContent`, bound to the model.
struct AddImageOcclusionNoteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: AddImageOcclusionModel
    @State private var selectedItem: PhotosPickerItem?

    let onSave: () -> Void

    init(onSave: @escaping () -> Void, preselectedDeckId: DeckID? = nil) {
        self.onSave = onSave
        _model = State(initialValue: AddImageOcclusionModel(preselectedDeckId: preselectedDeckId))
    }

    var body: some View {
        NavigationStack {
            AddImageOcclusionContent(
                model: model,
                selectedItem: $selectedItem
            )
            .toolbarVisibility(.hidden, for: .tabBar)
            .navigationTitle(L("Image Occlusion"))
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.loadDecks() }
            .confirmsDiscardingChanges(model.hasUnsavedChanges, inSheet: true)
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
                    .disabled(!model.canSave || model.isSaving)
                    .overlay {
                        if model.isSaving { ProgressView().scaleEffect(0.7) }
                    }
                }
            }
        }
    }
}

// MARK: - AddImageOcclusionContent

/// The Add Image Occlusion form: deck picker, image picker, mask summary,
/// content + tags fields. Bound to an `AddImageOcclusionModel`; owns no I/O
/// of its own, so it renders in a `#Preview` from a seeded model.
struct AddImageOcclusionContent: View {
    @Bindable var model: AddImageOcclusionModel
    @Binding var selectedItem: PhotosPickerItem?

    @Environment(\.palette) private var palette

    var body: some View {
        Form {
            Section(L("Deck")) {
                Picker(L("Deck"), selection: $model.selectedDeckId) {
                    ForEach(model.decks) { deck in
                        Text(deck.name).tag(deck.id)
                    }
                }
            }

            Section {
                Text("Add Image Occlusion", bundle: .module)
                    .foregroundStyle(palette.textPrimary)
            } header: {
                Text("Note Type", bundle: .module)
            } footer: {
                Text("Pick an image, draw occlusions over the regions you want to test, then save.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }

            Section {
                // Resolved in the (main-actor) ViewBuilder and captured by
                // value: the PhotosPicker label closure is Sendable, so it
                // can't read main-actor model state directly.
                let pickImageSymbol = model.selectedImage == nil
                    ? "photo.on.rectangle.angled"
                    : "photo.badge.plus"
                PhotosPicker(
                    selection: $selectedItem,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label(L("Pick image"), systemImage: pickImageSymbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: selectedItem) {
                    Task { await model.loadImage(from: selectedItem) }
                }
            } header: {
                Text("Image", bundle: .module)
            }

            OcclusionFormSections(image: model.selectedImage, draft: $model.draft, errorMessage: model.errorMessage)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    // The "no image yet" state — seeded decks + content, no UIImage so the
    // mask section stays hidden. Renders without a backend.
    let model = AddImageOcclusionModel()
    model.decks = [.sample, .filtered]
    model.selectedDeckId = DeckInfo.sample.id
    model.draft.header = "Diagram of the heart"
    model.draft.tagsText = "anatomy biology"
    return NavigationStack {
        AddImageOcclusionContent(
            model: model,
            selectedItem: .constant(nil)
        )
        .navigationTitle("Image Occlusion")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
#endif
