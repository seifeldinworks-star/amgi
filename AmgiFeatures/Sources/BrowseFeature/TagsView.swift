//
//  TagsView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

package import SwiftUI
import Theme
import AnkiClients
import Dependencies
import SwiftUINavigation

/// The tags of the collection: create, rename, delete and clean up.
@MainActor
package struct TagsView: View {
    @Environment(\.palette) private var palette

    @State private var model = TagsModel()
    @State private var destination: TagsDestination?

    package init() {}

    package var body: some View {
        presenting(chrome)
            .task {
                await loadTags()
            }
    }

    private var chrome: some View {
        stateContent
            .background(palette.background)
            .navigationTitle(L("Tags"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(L("Add Tag"), systemImage: "plus") { destination = .addTag("") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(L("Clear Unused Tags"), systemImage: "sparkles") {
                            Task { await model.clearUnusedTags() }
                        }
                        .disabled(model.isDeleting)
                    } label: {
                        Label(L("More"), systemImage: "ellipsis")
                    }
                }
            }
            .alert(
                L("Unused Tags Cleared"),
                isPresented: Binding(
                    get: { model.lastCleanupCount != nil },
                    set: { if !$0 { model.lastCleanupCount = nil } }
                ),
                presenting: model.lastCleanupCount
            ) { _ in
                Button(L("OK")) { model.lastCleanupCount = nil }
            } message: { count in
                Text(count == 0
                    ? "Every tag in your collection is still in use."
                    : "Removed \(count) tags that no note was using.", bundle: .module)
            }
    }

    @ViewBuilder
    private var stateContent: some View {
        if model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.allTags.isEmpty {
            ContentUnavailableView(
                L("No Tags"),
                systemImage: "tag.slash",
                description: Text("Your collection has no tags yet.", bundle: .module)
            )
        } else {
            tagListContent
        }
    }

    // MARK: - Extracted Sub-Views

    private var tagListContent: some View {
        List {
            Section(L("All Tags")) {
                ForEach(model.allTags, id: \.self) { tag in
                    tagRow(tag)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .listStyle(.insetGrouped)
    }

    /// Every modal the screen can show, read off the single `destination`.
    /// Lifted out of `body` so that stays a composition rather than an alert stack.
    private func presenting(_ content: some View) -> some View {
        content
            .sheet(isPresented: Binding($destination.addTag)) {
                addTagSheet
            }
            .confirmationDialog(
                L("Delete Tag?"),
                isPresented: Binding($destination.deleteTag),
                titleVisibility: .visible,
                presenting: pendingDeleteTag
            ) { tag in
                Button(L("Delete"), role: .destructive) {
                    Task { await deleteTag(tag) }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: { tag in
                Text("Delete \"\(tag)\"? This will remove it from all notes.", bundle: .module)
            }
            .alert(
                L("Rename Tag"),
                isPresented: Binding($destination.renameTag),
                presenting: pendingRename
            ) { rename in
                TextField(L("New name"), text: renameNameBinding)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button(L("Cancel"), role: .cancel) {}
                Button(L("Rename")) {
                    // Read now: the alert has cleared `destination` by the time a task runs.
                    let name = renameNameBinding.wrappedValue
                    Task { await renameTagAction(from: rename.original, to: name) }
                }
            } message: { rename in
                Text("Enter a new name for \"\(rename.original)\". It will be updated on all notes that use it.", bundle: .module)
            }
            .alert(L("Couldn't update tags"), isPresented: Binding($model.errorMessage)) {
                Button(L("OK")) {}
            } message: {
                Text(model.errorMessage ?? L("An unknown error occurred."))
            }
    }

    private var pendingDeleteTag: String? {
        if case .deleteTag(let tag) = destination { return tag }
        return nil
    }

    private var pendingRename: TagRename? {
        if case .renameTag(let rename) = destination { return rename }
        return nil
    }

    /// The rename alert's text field edits the draft in place inside
    /// `destination`, so there's no second copy of the name to keep in sync.
    private var renameNameBinding: Binding<String> {
        Binding(
            get: { pendingRename?.newName ?? "" },
            set: { newValue in
                guard var rename = pendingRename else { return }
                rename.newName = newValue
                destination = .renameTag(rename)
            }
        )
    }

    private var newTagNameBinding: Binding<String> {
        Binding(
            get: { if case .addTag(let name) = destination { return name }; return "" },
            set: { destination = .addTag($0) }
        )
    }

    private var addTagSheet: some View {
        NavigationStack {
            Form {
                Section(L("Tag Name")) {
                    TextField(L("e.g. anatomy::heart"), text: newTagNameBinding)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section {
                    Button(L("Create Tag")) {
                        Task { await createTag() }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .navigationTitle(L("New Tag"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { destination = nil }
                }
            }
        }
    }
}

private extension TagsView {
    @ViewBuilder
    func tagRow(_ tag: String) -> some View {
        Menu {
            Button(L("Rename"), systemImage: "pencil") {
                destination = .renameTag(TagRename(original: tag))
            }
            Button(L("Delete"), systemImage: "trash", role: .destructive) {
                destination = .deleteTag(tag)
            }
        } label: {
            HStack {
                Label(tag, systemImage: "tag.fill")
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "ellipsis")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressScale)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                destination = .deleteTag(tag)
            } label: {
                Label(L("Delete"), systemImage: "trash")
            }

            Button {
                destination = .renameTag(TagRename(original: tag))
            } label: {
                Label(L("Rename"), systemImage: "pencil")
            }
            .tint(palette.accent)
        }
    }

    // Thin delegators to the model: do the engine work, then reset the
    // view's selection/sheet/dialog state.

    func loadTags() async {
        await model.loadTags()
    }

    func createTag() async {
        let name = newTagNameBinding.wrappedValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if await model.createTag(name: name) {
            destination = nil
        }
    }

    func deleteTag(_ tag: String) async {
        await model.deleteTag(tag)
        destination = nil
    }

    func renameTagAction(from oldName: String, to newName: String) async {
        _ = await model.renameTag(from: oldName, to: newName)
        destination = nil
    }
}

#if DEBUG

#Preview {
    let _ = prepareDependencies {
        $0.tagClient.getAllTags = { ["anatomy", "anatomy::heart", "grammar", "n5", "vocab"] }
    }
    return NavigationStack {
        TagsView()
    }
    .environment(\.palette, .vividDark)
    .preferredColorScheme(.dark)
}

#endif
