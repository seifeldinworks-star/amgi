//
//  BrowseModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import AppCore
import AppShared
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme
import OSLog

/// Data state + load/search/mutation logic for the Browse screen. Mirrors
/// `DeckListModel`: the View owns navigation, sheets, selection, and the
/// toolbar, while the model owns I/O, paging, and query assembly so that
/// logic is testable in isolation and the View stays a thin presentation
/// wiring layer.
@Observable
@MainActor
final class BrowseModel {
    var searchText = ""
    /// A search the screen was opened for. Every other filter works inside it.
    @ObservationIgnored var scope: String?
    /// Surfaced when a batch mutation fails.
    var errorMessage: String?
    /// Every match, in order. The engine sorts, so the order covers the whole
    /// result and not only the rows loaded so far.
    private(set) var noteIDs: [NoteID] = []
    /// The rows loaded so far.
    private(set) var notes: [NoteRecord] = []
    /// How many of `noteIDs` were asked for. More than `notes.count` when a
    /// note was deleted in between.
    private var loadedCount = 0
    private var loadedKey: SearchKey?
    /// The typed text of the last search. Any other change to the key is one
    /// tap, and searches at once.
    @ObservationIgnored private var searchedText = ""
    private(set) var deckNames: [String] = []
    private(set) var tagNames: [String] = []
    var activeDeck: String?
    var activeTag: String?
    var sortOrder: NoteSortOrder = .newest
    private(set) var isLoading = false
    private(set) var isLoadingPage = false
    /// True when the last search threw, so the empty state can say "search
    /// failed" rather than "no results".
    private(set) var searchFailed = false
    private(set) var notetypeNames: [NotetypeID: String] = [:]

    /// First card of each note, resolved lazily by the row context menu.
    /// Cached here rather than in per-row `@State` so a row scrolling out and
    /// back doesn't re-issue the backend lookup.
    ///
    /// `@ObservationIgnored` on purpose: rows hold the resolved value in their
    /// own `@State` and reach this only through `firstCardID(for:)`. Observed,
    /// one row's entry landing would invalidate the menu button of every other
    /// row reading the dictionary — N writes fanning out to N rows on a scroll.
    @ObservationIgnored private var firstCardIDs: [NoteID: CardID] = [:]

    private let pageSize = 50

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.tagClient) private var tagClient
    @ObservationIgnored @Dependency(\.notetypesClient) private var notetypesClient

    // MARK: - Loading

    /// Everything the screen needs that isn't the note list itself. The list is
    /// driven separately by `.task(id: searchKey)`, which also covers the
    /// first load — searching here too would issue the same query twice.
    func loadInitial() async {
        deckNames = ((try? await deckClient.fetchAll()) ?? []).map(\.name)
        if let notetypes = try? await notetypesClient.listAll() {
            notetypeNames = Dictionary(uniqueKeysWithValues: notetypes.map { ($0.id, $0.name) })
        }
        // Last: it is the slow one, and only the tag filter needs it.
        tagNames = ((try? await tagClient.getAllTags()) ?? []).sorted()
    }

    struct SearchKey: Equatable {
        let query: String
        let order: NoteSortOrder
    }

    /// What the note list reflects. Drive `performSearch` from
    /// `.task(id: searchKey)` so a change cancels the in-flight search
    /// instead of racing it.
    var searchKey: SearchKey { SearchKey(query: buildQuery(), order: sortOrder) }

    /// Runs the current query, after a pause while the user is typing.
    ///
    /// A superseded call never writes: it is cancelled during the sleep, or its
    /// key no longer matches when the results arrive.
    func performSearch(debounce: Duration = .milliseconds(250)) async {
        if debounce > .zero, searchText != searchedText {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
        }
        // The search also runs on the way back from a note: the rows that were
        // loaded, and with them the place in the list, stay.
        await search(rows: searchKey == loadedKey ? max(pageSize, loadedCount) : pageSize)
    }

    /// Runs the query again after a change to the notes. As many rows as before
    /// are loaded, so the list stays where the user scrolled it.
    func refresh() async {
        await search(rows: max(pageSize, loadedCount))
    }

    private func search(rows: Int) async {
        isLoading = true
        searchedText = searchText
        let key = searchKey
        do {
            let ids = try await noteClient.search(key.query, key.order)
            let firstRows = try await noteClient.fetchAll(Array(ids.prefix(rows)))
            guard !Task.isCancelled, key == searchKey else { return }
            searchFailed = false
            noteIDs = ids
            notes = firstRows
            loadedCount = min(rows, ids.count)
            loadedKey = key
        } catch {
            guard !Task.isCancelled, key == searchKey else { return }
            // An empty list on failure is indistinguishable from "no matches",
            // so record the difference for the empty state to read.
            searchFailed = true
            noteIDs = []
            notes = []
            loadedCount = 0
        }
        isLoading = false
    }

    var hasMorePages: Bool { loadedCount < noteIDs.count }

    func loadNextPage() async {
        guard hasMorePages, !isLoading, !isLoadingPage else { return }
        isLoadingPage = true
        defer { isLoadingPage = false }
        let (ids, start) = (noteIDs, loadedCount)
        guard let page = try? await noteClient.fetchAll(Array(ids[start...].prefix(pageSize))),
              ids == noteIDs, start == loadedCount else { return }
        notes += page
        loadedCount = min(start + pageSize, ids.count)
    }

    /// Resolves (once) the first card of a note, for the row context menu.
    /// Returns the cached value when it's already known, so a row scrolling
    /// out and back doesn't re-issue the lookup.
    func firstCardID(for noteId: NoteID) async -> CardID? {
        if let cached = firstCardIDs[noteId] { return cached }
        guard let cardId = (try? await cardClient.idsOfNotes([noteId]))?.first else {
            return nil
        }
        firstCardIDs[noteId] = cardId
        return cardId
    }

    // MARK: - Mutations

    func delete(_ noteIDs: Set<NoteID>) async {
        await change(.delete, noteIDs) { try await noteClient.delete($0) }
    }

    func suspend(_ noteIDs: Set<NoteID>) async {
        await change(.suspend, noteIDs) { try await cardClient.suspend(cardClient.idsOfNotes($0)) }
    }

    func unsuspend(_ noteIDs: Set<NoteID>) async {
        await change(.unsuspend, noteIDs) { try await cardClient.unsuspend(cardClient.idsOfNotes($0)) }
    }

    func flag(_ noteIDs: Set<NoteID>, value: UInt32) async {
        await change(.flag, noteIDs) { try await cardClient.flag(cardClient.idsOfNotes($0), value) }
    }

    /// The engine applies a change to all of the notes or to none of them, as
    /// one step to undo.
    private func change(
        _ verb: BatchVerb, _ noteIDs: Set<NoteID>, _ work: ([NoteID]) async throws -> Void
    ) async {
        do {
            try await work(Array(noteIDs))
        } catch {
            Log.browse.error("\(verb.rawValue) failed: \(error)")
            errorMessage = Self.batchFailureMessage(verb, failures: noteIDs.count, reason: error.localizedDescription)
        }
        await refresh()
    }

    // MARK: - Query

    private func buildQuery() -> String {
        var parts = [scope].compactMap(\.self)
        if let activeDeck { parts.append(DeckSearch.term(activeDeck)) }
        if let activeTag { parts.append(DeckSearch.tagTerm(activeTag)) }
        let typed = searchText.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return parts.joined(separator: " ") }
        // "a or b" must not escape the filters in front of it.
        return (parts + [parts.isEmpty ? typed : "(\(typed))"]).joined(separator: " ")
    }
}

// MARK: - Batch failure messages

enum BatchVerb: String {
    case delete, suspend, unsuspend, flag
}

extension BrowseModel {
    static func batchFailureMessage(_ verb: BatchVerb, failures: Int, reason: String) -> String {
        switch verb {
        case .delete: L("Couldn't delete \(failures) items: \(reason)")
        case .suspend: L("Couldn't suspend \(failures) items: \(reason)")
        case .unsuspend: L("Couldn't unsuspend \(failures) items: \(reason)")
        case .flag: L("Couldn't flag \(failures) items: \(reason)")
        }
    }
}
