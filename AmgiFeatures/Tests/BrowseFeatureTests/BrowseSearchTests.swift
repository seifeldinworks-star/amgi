//
//  BrowseSearchTests.swift
//  BrowseFeatureTests
//
//  Created by Vladimir Gusev on 15.08.2026.
//

import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Testing
import Foundation
@testable import BrowseFeature

/// `performSearch` is driven from `.task(id: model.searchKey)`, so it gets
/// cancelled and restarted on every keystroke. These tests pin the two
/// cancellation points that make that safe — without them, typing issued one
/// racing backend search per character and the list showed whichever returned
/// last rather than the one the user typed.
@Suite("BrowseModel search")
@MainActor
struct BrowseSearchTests {

    private nonisolated static func note(_ id: NoteID) -> NoteRecord {
        NoteRecord(id: id, guid: "", mid: NotetypeID(1), mod: 0, tags: "", flds: "", sfld: "note \(id)", csum: 0)
    }

    private nonisolated static func ids(_ range: ClosedRange<Int64>) -> [NoteID] { range.map { NoteID($0) } }

    /// Counts backend hits across concurrent callers.
    private final class CallLog: @unchecked Sendable {
        private let lock = NSLock()
        private var queries: [String] = []

        func record(_ query: String) {
            lock.lock()
            defer { lock.unlock() }
            queries.append(query)
        }

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return queries
        }
    }

    // MARK: searchQuery

    @Test("text, deck and tag fold into one query, and typed text cannot escape the filters")
    func queryFoldsAllFilters() {
        let model = BrowseModel()
        #expect(model.searchKey.query.isEmpty)

        model.searchText = "a or b"
        #expect(model.searchKey.query == "a or b")

        model.activeTag = "step_1"
        model.activeDeck = "AnKing"
        #expect(model.searchKey.query == #"deck:"AnKing" tag:"step\_1" (a or b)"#)
    }

    // MARK: Paging

    @Test("rows load in pages, and a refresh keeps as many as were loaded")
    func pagesAndRefresh() async {
        await withDependencies {
            $0.noteClient.search = { _, _ in Self.ids(1...120) }
            // Note 3 was deleted after the search.
            $0.noteClient.fetchAll = { $0.filter { $0 != NoteID(3) }.map(Self.note) }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)
            #expect(model.notes.count == 49)

            await model.loadNextPage()
            #expect(model.notes.count == 99)
            #expect(model.notes.last?.id == NoteID(100))

            await model.refresh()
            #expect(model.notes.count == 99)

            // Coming back from a note runs the same search again.
            await model.performSearch(debounce: .zero)
            #expect(model.notes.count == 99)

            await model.loadNextPage()
            #expect(model.notes.last?.id == NoteID(120))
            #expect(!model.hasMorePages)
        }
    }

    // MARK: Changes to many notes

    @Test("a bulk change reaches the engine as one call")
    func bulkChangeIsOneCall() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.search = { _, _ in [] }
            $0.noteClient.fetchAll = { _ in [] }
            $0.cardClient.idsOfNotes = { $0.map { CardID($0.rawValue * 10) } }
            $0.cardClient.suspend = { cards in log.record("\(cards.map(\.rawValue).sorted())") }
        } operation: {
            let model = BrowseModel()
            await model.suspend([NoteID(1), NoteID(2)])
            #expect(log.all == ["[10, 20]"])
            #expect(model.errorMessage == nil)
        }
    }

    // MARK: Debounce

    @Test("a search cancelled during the debounce never reaches the backend")
    func cancelledDuringDebounceNeverSearches() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { query, _ in
                log.record(query)
                return []
            }
        } operation: {
            let model = BrowseModel()
            model.searchText = "abc"

            let task = Task { await model.performSearch() }
            task.cancel()
            await task.value

            #expect(log.all.isEmpty, "cancelled before the debounce elapsed, so no query should have been issued")
        }
    }

    @Test("with the debounce waived the search runs immediately")
    func waivedDebounceSearchesImmediately() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { query, _ in
                log.record(query)
                return [NoteID(1)]
            }
        } operation: {
            let model = BrowseModel()
            model.searchText = "abc"
            await model.performSearch(debounce: .zero)

            #expect(log.all == ["abc"])
            #expect(model.notes.map(\.id) == [NoteID(1)])
            #expect(!model.isLoading)
        }
    }

    @Test("only typing waits: opening the screen or picking a deck searches at once")
    func onlyTypingWaits() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { query, _ in
                log.record(query)
                return []
            }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .seconds(3600))
            model.activeDeck = "AnKing"
            await model.performSearch(debounce: .seconds(3600))
            #expect(log.all == ["", #"deck:"AnKing""#])
        }
    }

    // MARK: Stale results

    @Test("a search cancelled mid-flight does not write its results")
    func cancelledMidFlightDoesNotWriteResults() async {
        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { _, _ in
                // Long enough that the cancellation below lands while this is
                // still in flight. Cancellation is not observed here, so the
                // call returns normally and only the post-await guard can stop
                // the write.
                try? await Task.sleep(for: .milliseconds(200))
                return [NoteID(99)]
            }
        } operation: {
            let model = BrowseModel()
            model.searchText = "abc"

            let task = Task { await model.performSearch(debounce: .zero) }
            try? await Task.sleep(for: .milliseconds(50))
            task.cancel()
            await task.value

            #expect(model.notes.isEmpty, "a superseded search must not write to the list")
        }
    }

    // MARK: Failure surfacing

    @Test("a failed search is distinguishable from an empty one")
    func failedSearchIsDistinguishable() async {
        struct Boom: Error {}

        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { _, _ in throw Boom() }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)

            #expect(model.notes.isEmpty)
            #expect(model.searchFailed)
        }

        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { _, _ in [] }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)

            #expect(model.notes.isEmpty)
            #expect(!model.searchFailed, "an empty result set is not a failure")
        }
    }

    @Test("a successful search clears a previous failure")
    func successClearsPreviousFailure() async {
        struct Boom: Error {}

        let shouldThrow = CallLog()
        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { query, _ in
                shouldThrow.record(query)
                if shouldThrow.all.count == 1 { throw Boom() }
                return [NoteID(1)]
            }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)
            #expect(model.searchFailed)

            await model.performSearch(debounce: .zero)
            #expect(!model.searchFailed)
            #expect(model.notes.map(\.id) == [NoteID(1)])
        }
    }

    // MARK: Initial load

    @Test("loadInitial does not search — the keyed task owns that")
    func loadInitialDoesNotSearch() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.fetchAll = { $0.map(Self.note) }
            $0.noteClient.search = { query, _ in
                log.record(query)
                return []
            }
            $0.deckClient.fetchAll = { [] }
            $0.tagClient.getAllTags = { [] }
            $0.notetypesService.getNotetypeNames = { [] }
        } operation: {
            let model = BrowseModel()
            await model.loadInitial()

            #expect(log.all.isEmpty, "searching here too would issue the first query twice")
        }
    }
}
