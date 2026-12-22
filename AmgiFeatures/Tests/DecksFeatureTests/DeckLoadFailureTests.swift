//
//  DeckLoadFailureTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import Dependencies
import Testing
@testable import DecksFeature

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
