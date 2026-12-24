//
//  DeckLoadFailureTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import Testing
import UI
@testable import DecksFeature

@MainActor
struct LibraryTodayTests {
    @Test func theLibraryCountsAndStartsTodaysDecksButListsAll() async {
        let profile = UUID().uuidString
        let tree = [("German", 90), ("Heart", 5), ("Lungs", 6)].enumerated().map { index, deck in
            DeckTreeNode(
                id: DeckID(Int64(index)), name: deck.0, fullName: deck.0,
                counts: DeckCounts(newCount: 0, learnCount: 0, reviewCount: deck.1)
            )
        }
        var today = TodayDecks()
        today.turn(DeckID(0), on: false, in: tree)
        today.save(profileID: profile)
        defer { TodayDecks().save(profileID: profile) }
        await withDependencies {
            $0.deckClient.fetchTree = { tree }
            $0.statsClient.fetchGraphs = { _, _ in GraphsSnapshot() }
            $0.statsClient.studyPace = { StudyPace() }
        } operation: {
            let store = CollectionStore(profileID: { profile })
            await withDependencies { $0.collectionStore = store } operation: {
                let model = DeckListModel()
                await model.load()
                guard case let .loaded(rows, hero, _) = model.state else {
                    Issue.record("showed \(model.state)")
                    return
                }
                #expect(rows.count == 3)
                #expect(hero.totalDue == 11 && hero.deckCount == 2)
                #expect(model.firstReviewableDeck()?.name == "Heart")
            }
        }
    }
}

/// A failure must never look like an empty deck.
@MainActor
struct DeckLoadFailureTests {
    private struct Failure: Error {}

    @Test func countsThatDoNotLoadAreReportedUntilTheyDo() async {
        await withDependencies {
            $0.deckClient.countsForDeck = { _ in throw Failure() }
        } operation: {
            let model = DeckDetailModel(deck: DeckInfo(id: DeckID(1), name: "Deck"))
            await model.loadCounts()
            #expect(model.hasLoaded)
            #expect(model.loadError != nil)
        }
    }

    @Test func aDeckThatCannotBeDeletedSaysSo() async {
        await withDependencies {
            $0.deckClient.delete = { _ in throw Failure() }
        } operation: {
            let model = DeckListModel()
            await model.delete(DeckID(1))
            #expect(model.deleteError != nil)
        }
    }
}
