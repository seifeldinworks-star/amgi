//
//  BrowseView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import SwiftUI
import AppCore
import AppShared
import AnkiClients
import AnkiKit
import Dependencies
import Theme
import UI
import SwiftUINavigation

private extension NoteSortOrder {
    var title: String {
        switch self {
        case .newest: L("Date (newest)")
        case .title: L("Title (A→Z)")
        case .notetype: L("Type (A→Z)")
        }
    }
}

/// Browse container: owns navigation, sheets, selection, and the toolbar,
/// and drives a `BrowseModel` for load/search/paging + note mutations.
/// Rendering is delegated to `BrowseContent`; the model owns all I/O so the
/// View is thin presentation wiring with no direct engine access.
package struct BrowseView: View {
    @Environment(\.palette) private var palette
    @State private var model: BrowseModel
    @State private var selectionState = BrowseSelectionState()
    @State private var destination: BrowseDestination?
    @State private var pendingTool: BrowseTool?
    @FocusState private var searchFocused: Bool
    private var title = L("Browse")

    package init() {
        _model = State(initialValue: BrowseModel())
    }

    /// The notes with `tag`.
    package init(tag: String) {
        let model = BrowseModel()
        model.activeTag = tag
        _model = State(initialValue: model)
    }

    /// The notes a search finds, under a name of their own.
    package init(title: String, scope: String) {
        let model = BrowseModel()
        model.scope = scope
        _model = State(initialValue: model)
        self.title = title
    }

    /// Seeded init for previews and tests — `BrowseModel` stays package-internal
    /// so the target's public surface is the four entry views, nothing more.
    init(model: BrowseModel) {
        _model = State(initialValue: model)
    }

    // The body is split into small layered computed views: a single chained
    // expression here blows past the Swift type-checker's time budget, so each
    // layer applies only a few modifiers.
    package var body: some View {
        @Bindable var model = model
        decoratedContent
            .searchable(text: $model.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search notes..."))
            .searchFocused($searchFocused)
            .task { await model.loadInitial() }
            // Keyed on the query and its order, so every change restarts one
            // search — SwiftUI cancels the previous run, which is what
            // debounces the typing and keeps a stale result from landing.
            .task(id: model.searchKey) { await model.performSearch() }
            .sensoryFeedback(trigger: selectionState.isSelectMode) { _, entered in
                entered ? .selection : nil
            }
    }

    private var decoratedContent: some View {
        dialogContent
            .navigationTitle(selectionState.isSelectMode ? L("\(selectionState.count) selected") : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .toolbarVisibility(selectionState.isSelectMode ? .hidden : .automatic, for: .tabBar)
            .navigationDestination(item: $pendingTool) { tool in
                switch tool {
                case .duplicates: DuplicatesView()
                }
            }
            .sheet(item: $destination.questions) { source in
                QuestionListSheet(search: source.search)
            }
    }

    private var dialogContent: some View {
        sheetContent
            .confirmationDialog(
                L("Delete this note?"),
                isPresented: Binding($destination.deleteNote),
                presenting: pendingSwipeDelete
            ) { note in
                Button(L("Delete"), role: .destructive) {
                    Task { await model.delete([note.id]) }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("This action cannot be undone.", bundle: .module)
            }
            .confirmationDialog(
                L("Delete \(selectionState.count) notes?"),
                isPresented: $destination.deleteSelected
            ) {
                Button(L("Delete"), role: .destructive) {
                    deleteSelected()
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text("This action cannot be undone.", bundle: .module)
            }
    }

    private var pendingSwipeDelete: NoteRecord? {
        if case .deleteNote(let note) = destination { return note }
        return nil
    }

    @ViewBuilder
    private var sheetContent: some View {
        @Bindable var model = model
        BrowseContent(
            model: model,
            selectionState: $selectionState,
            onSwipeDelete: { destination = .deleteNote($0) },
            onPickDeck: { destination = .pickDeck },
            onPickTag: { destination = .pickTag }
        )
        .sheet(isPresented: $destination.addNote) {
            AddNoteView {
                Task { await model.refresh() }
            }
        }
        #if canImport(UIKit)
        .sheet(isPresented: $destination.addImageOcclusion) {
            AddImageOcclusionNoteView { Task { await model.refresh() } }
        }
        #endif
        .messageAlert(L("Some changes didn't apply"), message: $model.errorMessage)
        .sheet(isPresented: $destination.findReplaceSelected) {
            FindReplaceSheet(noteIDs: Array(selectionState.selectedNoteIDs)) {
                Task { await model.refresh() }
            }
        }
        .sheet(isPresented: $destination.findReplaceAll) {
            FindReplaceSheet(noteIDs: []) {
                Task { await model.refresh() }
            }
        }
        .sheet(isPresented: $destination.batchTag) {
            BatchTagSheet(noteIDs: selectionState.selectedNoteIDs) {
                Task {
                    selectionState.exitSelectMode()
                    await model.refresh()
                }
            }
        }
        .sheet(isPresented: $destination.pickDeck) {
            FilterPicker(title: L("Deck"), allTitle: L("All Decks"), names: model.deckNames, selection: $model.activeDeck)
        }
        .sheet(isPresented: $destination.pickTag) {
            FilterPicker(title: L("Tag"), allTitle: L("All Tags"), names: model.tagNames, selection: $model.activeTag)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if selectionState.isSelectMode {
            ToolbarItem(placement: .primaryAction) {
                Button(L("Select All")) { selectionState.selectedNoteIDs = Set(model.noteIDs) }
                    .disabled(selectionState.count == model.noteIDs.count)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Done")) {
                    selectionState.exitSelectMode()
                }
            }
            selectionToolbar
        } else {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(L("Add Note"), systemImage: "square.and.pencil") {
                        destination = .addNote
                    }
                    .keyboardShortcut("n", modifiers: .command)
                    Button(L("Add Image Occlusion"), systemImage: "rectangle.on.rectangle") {
                        destination = .addImageOcclusion
                    }
                } label: {
                    Label(L("Add"), systemImage: "plus")
                }
                .tint(palette.textPrimary)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !model.notes.isEmpty {
                        Section {
                            Button(L("Select"), systemImage: "checkmark.circle") {
                                selectionState.enterSelectMode()
                            }
                        }
                        Section {
                            Picker(L("Sort By"), selection: $model.sortOrder) {
                                ForEach(NoteSortOrder.allCases, id: \.self) { order in
                                    Text(order.title).tag(order)
                                }
                            }
                            .pickerStyle(.inline)
                        }
                    }
                    Section {
                        Button(L("Find"), systemImage: "magnifyingglass") {
                            searchFocused = true
                        }
                        .keyboardShortcut("f", modifiers: .command)
                        Button(L("Find Duplicates"), systemImage: "doc.on.doc") {
                            pendingTool = .duplicates
                        }
                        Button(L("Find & Replace"), systemImage: "text.magnifyingglass") {
                            destination = .findReplaceAll
                        }
                    }
                    Section {
                        Button(L("Question Numbers"), systemImage: "list.number") {
                            destination = .questions(QuestionSource(search: model.searchKey.query))
                        }
                    }
                } label: {
                    Label(L("More"), systemImage: "ellipsis")
                }
                .tint(palette.textPrimary)
            }
        }
    }

    @ToolbarContentBuilder
    private var selectionToolbar: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Button(L("Unsuspend"), systemImage: "play.circle") { changeSelected(model.unsuspend) }
                Button(L("Suspend"), systemImage: "pause.circle") { changeSelected(model.suspend) }
            } label: {
                Label(L("Suspend"), systemImage: "playpause.circle")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Button { applyFlag(1) } label: { Label(L("Red flag"),       systemImage: "flag.fill") }
                Button { applyFlag(2) } label: { Label(L("Orange flag"),    systemImage: "flag.fill") }
                Button { applyFlag(3) } label: { Label(L("Green flag"),     systemImage: "flag.fill") }
                Button { applyFlag(4) } label: { Label(L("Blue flag"),      systemImage: "flag.fill") }
                Button { applyFlag(5) } label: { Label(L("Pink flag"),      systemImage: "flag.fill") }
                Button { applyFlag(6) } label: { Label(L("Turquoise flag"), systemImage: "flag.fill") }
                Button { applyFlag(7) } label: { Label(L("Purple flag"),    systemImage: "flag.fill") }
                Divider()
                Button { applyFlag(0) } label: { Label(L("Clear flag"),     systemImage: "flag.slash") }
            } label: {
                Label(L("Flag"), systemImage: "flag")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button {
                destination = .batchTag
            } label: {
                Label(L("Tags"), systemImage: "tag")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Button(L("Find & Replace"), systemImage: "text.magnifyingglass") {
                    destination = .findReplaceSelected
                }
                Button(L("Question Numbers"), systemImage: "list.number") {
                    let notes = selectionState.selectedNoteIDs.map { String($0.rawValue) }
                    destination = .questions(QuestionSource(search: "nid:" + notes.joined(separator: ",")))
                }
            } label: {
                Label(L("More"), systemImage: "ellipsis.circle")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button(role: .destructive) {
                destination = .deleteSelected
            } label: {
                Label(L("Delete"), systemImage: "trash")
            }
            .disabled(selectionState.isEmpty)
        }
    }

    // MARK: - Selection actions

    /// Capture the current selection, drop out of select mode for snappy
    /// feedback, then run the batch mutation on the model.
    private func changeSelected(_ change: @escaping (Set<NoteID>) async -> Void) {
        let ids = selectionState.selectedNoteIDs
        selectionState.exitSelectMode()
        Task { await change(ids) }
    }

    private func applyFlag(_ value: UInt32) {
        let ids = selectionState.selectedNoteIDs
        selectionState.exitSelectMode()
        Task { await model.flag(ids, value: value) }
    }

    private func deleteSelected() {
        let ids = selectionState.selectedNoteIDs
        selectionState.exitSelectMode()
        Task { await model.delete(ids) }
    }
}

// MARK: - BrowseContent

/// Pure rendering for the Browse screen: the note list (with select-mode,
/// swipe-to-delete, and paging hooks) plus the deck/tag filter bar. Reads
/// state from the model and drives mutations through it, but owns no I/O of
/// its own — so it renders in a `#Preview` from a seeded model.
struct BrowseContent: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.palette) private var palette
    let model: BrowseModel
    @Binding var selectionState: BrowseSelectionState
    let onSwipeDelete: (NoteRecord) -> Void
    let onPickDeck: () -> Void
    let onPickTag: () -> Void

    var body: some View {
        statefulContent
            .topBar { filterBar }
    }

    @ViewBuilder
    private var statefulContent: some View {
        if model.notes.isEmpty && !model.isLoading && model.searchText.isEmpty
            && model.activeDeck == nil && model.activeTag == nil && model.scope == nil {
            ContentUnavailableView(
                L("Browse Notes"),
                systemImage: "magnifyingglass",
                description: Text("Search by content, tags, or filter by deck.", bundle: .module)
            )
        } else if model.notes.isEmpty && !model.isLoading && model.searchFailed {
            ContentUnavailableView {
                Label(L("Search Failed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text("The collection couldn't be searched.", bundle: .module)
            } actions: {
                Button(L("Try Again")) {
                    Task { await model.performSearch(debounce: .zero) }
                }
            }
        } else if model.notes.isEmpty && !model.isLoading {
            ContentUnavailableView.search(text: model.searchText)
        } else {
            noteList
        }
    }

    // MARK: - Note List

    private var noteList: some View {
        List(selection: listSelection) {
            ForEach(model.notes, id: \.id) { note in
                noteRow(note)
                    .listRowBackground(
                        (NoteMark.rowBackground(
                            tags: note.tags,
                            isSelected: selectionState.contains(note.id),
                            scheme: colorScheme
                        ) ?? .clear).background(palette.surfaceElevated)
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            onSwipeDelete(note)
                        } label: {
                            Label(L("Delete"), systemImage: "trash")
                        }
                    }
            }

            if model.isLoading || model.isLoadingPage {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .amgiScreenBackground()
        .contentMargins(.top, AmgiSpacing.xs, for: .scrollContent)
        #if os(iOS)
        .environment(\.editMode, $selectionState.listEditMode)
        #endif
    }

    private var listSelection: Binding<Set<NoteID>>? {
        #if os(iOS)
        $selectionState.listSelection
        #else
        nil
        #endif
    }

    @ViewBuilder
    private func noteRow(_ note: NoteRecord) -> some View {
        HStack {
            if selectionState.isSelectMode {
                #if os(iOS)
                NoteRowView(note: note, notetypeName: model.notetypeNames[note.mid])
                    .onAppear { onRowAppear(note) }
                #else
                Button {
                    selectionState.toggle(note.id)
                } label: {
                    HStack {
                        Image(systemName: selectionState.contains(note.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selectionState.contains(note.id) ? palette.accent : palette.textSecondary)
                            .accessibilityHidden(true)
                        NoteRowView(note: note, notetypeName: model.notetypeNames[note.mid])
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressScale)
                .accessibilityAddTraits(selectionState.contains(note.id) ? .isSelected : [])
                .onAppear { onRowAppear(note) }
                #endif
            } else {
                HStack {
                    NavigationLink {
                        NoteEditingDestinationView(note: note) {
                            Task { await model.refresh() }
                        }
                    } label: {
                        NoteRowView(note: note, notetypeName: model.notetypeNames[note.mid])
                            .onAppear { onRowAppear(note) }
                    }
                    .navigationLinkIndicatorVisibility(.hidden)
                    NoteContextMenuButton(model: model, noteId: note.id) {
                        Task { await model.refresh() }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                        selectionState.enterSelectMode(preselect: note.id)
                    }
                )
                // The long press is the only way into select mode, and it's
                // not a gesture VoiceOver can perform — expose it as a named
                // action in the rotor as well.
                .accessibilityAction(named: L("Select")) {
                    selectionState.enterSelectMode(preselect: note.id)
                }
            }
        }
    }

    /// Pages in the next batch as the last row appears.
    private func onRowAppear(_ note: NoteRecord) {
        if note.id == model.notes.last?.id {
            Task { await model.loadNextPage() }
        }
    }

    // MARK: - Filter Bar

    /// Two buttons instead of a strip of chips: a big shared deck brings
    /// thousands of tags, which only a searchable list can handle.
    private var filterBar: some View {
        HStack(spacing: AmgiSpacing.sm) {
            filterButton(model.activeDeck, all: L("All Decks"), systemImage: "rectangle.stack", action: onPickDeck)
            filterButton(model.activeTag, all: L("All Tags"), systemImage: "tag", action: onPickTag)
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
        .padding(.vertical, AmgiSpacing.sm)
    }

    private func filterButton(
        _ name: String?, all: String, systemImage: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(name.map(DeckName.last) ?? all, systemImage: systemImage)
                .amgiFont(.body)
                .lineLimit(1)
                .foregroundStyle(name == nil ? palette.textPrimary : palette.onAccent)
                .padding(.horizontal, AmgiSpacing.md)
                .padding(.vertical, AmgiSpacing.sm)
                .background(name == nil ? palette.surface : palette.fill(.accent), in: Capsule())
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(name ?? all)
    }
}

private extension View {
    /// Pins a bar above the list that rows scroll under without showing through.
    @ViewBuilder
    func topBar(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .top, content: bar)
        } else {
            safeAreaInset(edge: .top) { bar().background(.bar) }
        }
    }
}

// MARK: - NoteContextMenuButton

/// Resolves the first cardId for a note lazily on first appear, then shows
/// CardContextMenu.
///
/// The resolved ID is held in local `@State` while the model keeps the shared
/// cache behind `firstCardID(for:)` — so scrolling a row out and back still
/// doesn't re-issue the backend lookup, but one row resolving no longer
/// invalidates every other row's menu button.
@MainActor
struct NoteContextMenuButton: View {
    let model: BrowseModel
    let noteId: NoteID
    var onSuccess: (() -> Void)?

    @State private var cardId: CardID?

    var body: some View {
        Group {
            if let cardId {
                CardContextMenu(
                    cardId: cardId,
                    noteId: noteId,
                    onSuccess: onSuccess
                )
            } else {
                Image(systemName: "ellipsis")
                    .amgiFont(.bodyEmphasis)
                    .frame(width: 32, height: 44)
                    .foregroundStyle(.tertiary)
            }
        }
        .task(id: noteId) {
            cardId = await model.firstCardID(for: noteId)
        }
    }
}

// MARK: - NoteRowView

struct NoteRowView: View {
    @Environment(\.palette) private var palette
    let note: NoteRecord
    let notetypeName: String?

    private var title: String { CardText.title(note.firstField) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.isEmpty ? L("No text") : title)
                .amgiFont(.body)
                .foregroundStyle(title.isEmpty ? palette.textSecondary : palette.textPrimary)
                .lineLimit(2)
            if let subtitle = composeNoteSubtitle(notetypeName: notetypeName, tags: note.tags) {
                Text(subtitle)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.noteClient.search = { _, _ in [NoteID(1), NoteID(2)] }
        $0.noteClient.fetchAll = { _ in
            [
                NoteRecord(id: NoteID(1), guid: "g1", mid: NotetypeID(1), mod: 0,
                           tags: "cardio::murmurs", fields: ["{{c1::Aortic stenosis}} radiates to the carotids"]),
                NoteRecord(id: NoteID(2), guid: "g2", mid: NotetypeID(1), mod: 0,
                           tags: "marked", fields: ["Bonjour<br>le monde"]),
            ]
        }
        $0.deckClient.fetchAll = { [] }
        $0.tagClient.getAllTags = { ["cardio::murmurs", "marked"] }
        $0.notetypesClient.listAll = { [] }
    }
    return NavigationStack { BrowseView() }
}
#endif
