//
//  BatchTagSheet.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 03.05.2026.
//

import SwiftUI
import AnkiClients
import AnkiKit
import Dependencies
import SwiftUINavigation
import Theme

struct BatchTagSheet: View {
    let onApplied: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var model: BatchTagModel
    @State private var newTagName = ""

    init(noteIDs: Set<NoteID>, onApplied: @escaping () -> Void) {
        _model = State(initialValue: BatchTagModel(noteIDs: noteIDs))
        self.onApplied = onApplied
    }

    private var isNewTagBlank: Bool {
        newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            form
                .amgiScreenBackground()
                .searchable(text: $model.search, prompt: L("Search tags"))
                .navigationTitle(L("\(model.noteCount) notes"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Cancel")) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Apply")) { apply() }
                            .disabled(model.checkedTags.isEmpty || model.isApplying)
                    }
                }
                .task { await model.loadTags() }
                .alert(L("Couldn't update tags"), isPresented: Binding($model.errorMessage)) {
                    Button(L("OK"), role: .cancel) {}
                } message: {
                    Text(model.errorMessage ?? "")
                }
        }
    }

    private var form: some View {
        Form {
            Section {
                Picker(L("Tags"), selection: $model.mode) {
                    Text("Add", bundle: .module).tag(BatchTagModel.Mode.add)
                    Text("Remove", bundle: .module).tag(BatchTagModel.Mode.remove)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if model.mode == .add {
                Section(L("New tag")) {
                    HStack {
                        TextField(L("Add new tag"), text: $newTagName)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button(L("Add")) {
                            model.addNewTag(newTagName)
                            newTagName = ""
                        }
                        .disabled(isNewTagBlank)
                    }
                }
            }

            Section {
                if model.isLoading {
                    ProgressView()
                } else if model.tags.isEmpty {
                    Text(
                        model.mode == .add ? "No tags yet" : "These notes don't have any tags.",
                        bundle: .module
                    )
                    .foregroundStyle(palette.textSecondary)
                } else {
                    ForEach(model.shownTags, id: \.self, content: tagRow)
                }
            } header: {
                Text(model.mode == .add ? "Existing tags" : "Tags on Notes", bundle: .module)
            } footer: {
                if model.mode == .remove, !model.tags.isEmpty {
                    Text("Removing a tag also removes the tags inside it.", bundle: .module)
                }
            }
        }
    }

    private func tagRow(_ tag: String) -> some View {
        let isChecked = model.checkedTags.contains(tag)
        return Button {
            model.toggle(tag)
        } label: {
            HStack {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isChecked ? palette.accent : palette.textSecondary)
                Text(tag).foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }

    private func apply() {
        Task {
            guard await model.apply() else { return }
            onApplied()
            dismiss()
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.tagClient.getAllTags = { ["grammar", "vocab", "n5", "verb", "adjective"] }
        $0.noteClient.fetchAll = { _ in [] }
    }
    return BatchTagSheet(noteIDs: [NoteID(1), NoteID(2)], onApplied: {})
}
#endif
