//
//  DeckTemplateListView.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

package import SwiftUI
import Theme
import UI
import AnkiClients
import AnkiKit
import CasePaths
import Dependencies
import SwiftUINavigation

@CasePathable
enum DeckTemplateListDestination {
    case edit(NotetypeNameId)
    case rename(NotetypeNameId, to: String)
    case delete(NotetypeNameId)
}

/// Lists every notetype, to edit, rename or delete.
package struct DeckTemplateListView: View {
    @Environment(\.palette) private var palette

    @State private var model = DeckTemplateListModel()

    @State private var searchText = ""
    @State private var destination: DeckTemplateListDestination?

    package init() {}

    private var filteredEntries: [NotetypeNameId] {
        filterDeckTemplateEntries(model.entries, searchText: searchText)
    }

    package var body: some View {
        mainContent
            .background(palette.background)
            .navigationTitle(L("Card Templates"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: L("Search notetypes"))
            .sheet(item: $destination.edit) { notetype in
                TemplateEditorView(
                    notetypeId: notetype.id,
                    initialTemplateIndex: 0,
                    mode: .manager,
                    onSaved: { await model.loadTemplates() }
                )
            }
            .alert(
                L("Rename notetype"),
                isPresented: Binding($destination.rename),
                presenting: renaming
            ) { notetype in
                TextField(L("New name"), text: newName)
                Button(L("Cancel"), role: .cancel) {}
                Button(L("Save")) {
                    // Read now: the alert has cleared `destination` by the time a task runs.
                    let name = newName.wrappedValue
                    Task { await model.rename(notetype, to: name) }
                }
            } message: { Text($0.name) }
            .confirmationDialog(
                L("Delete notetype"),
                isPresented: Binding($destination.delete),
                titleVisibility: .visible,
                presenting: deleting
            ) { notetype in
                Button(L("Delete"), role: .destructive) { Task { await model.delete(notetype) } }
                Button(L("Cancel"), role: .cancel) {}
            } message: { notetype in
                Text("Delete \"\(notetype.name)\"? Cards using this notetype will be removed too.", bundle: .module)
            }
            .messageAlert(L("Couldn't update notetype"), message: $model.actionError)
            .task { await model.loadTemplates() }
    }

    @ViewBuilder
    private var mainContent: some View {
        if model.isLoading {
            ProgressView()
        } else if let errorMessage = model.errorMessage {
            AmgiStatusMessageView(
                title: L("Could not load templates"),
                message: errorMessage,
                systemImage: "exclamationmark.triangle",
                tone: .warning
            )
        } else if model.entries.isEmpty {
            ContentUnavailableView(
                L("No notetypes"),
                systemImage: "square.stack.3d.up.slash",
                description: Text("This collection has no notetypes yet.", bundle: .module)
            )
        } else if filteredEntries.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            NotetypeList(
                entries: filteredEntries,
                onSelect: { destination = .edit($0) },
                onRequestDelete: { destination = .delete($0) },
                onRequestRename: { destination = .rename($0, to: $0.name) }
            )
        }
    }

    private var renaming: NotetypeNameId? {
        if case .rename(let notetype, _) = destination { return notetype }
        return nil
    }

    private var deleting: NotetypeNameId? {
        if case .delete(let notetype) = destination { return notetype }
        return nil
    }

    private var newName: Binding<String> {
        Binding(
            get: { if case .rename(_, let name) = destination { return name }; return "" },
            set: { name in renaming.map { destination = .rename($0, to: name) } }
        )
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.notetypesClient.listAll = {
            [
                NotetypeNameId(id: NotetypeID(1), name: "Basic"),
                NotetypeNameId(id: NotetypeID(2), name: "Basic (and reversed card)"),
                NotetypeNameId(id: NotetypeID(3), name: "Cloze"),
            ]
        }
    }
    return NavigationStack {
        DeckTemplateListView()
    }
}
#endif
