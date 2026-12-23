//
//  FilteredDeckTests.swift
//  AnkiClientsTests
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiProtoBridge
import Dependencies
import Testing

@Suite struct FilteredDeckTests {
    @Test func fillingADeckTwiceReplacesItsCards() async throws {
        try await withScratchCollection("filtered") { backend, _ in
            try await addNote("alpha", to: backend)
            try await addNote("beta", to: backend)
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let decks = DeckClient.liveValue, cards = CardClient.liveValue
                let alpha = try await cards.search("alpha"), beta = try await cards.search("beta")

                let focus = try await decks.fillFilteredDeck("Focus", alpha)
                #expect(try await cards.search("deck:Focus") == alpha)
                #expect(try await SchedulerClient.liveValue.getQueuedCards(5).cards.isEmpty == false)
                #expect(try await decks.fillFilteredDeck("Focus", beta) == focus)
                #expect(try await cards.search("deck:Focus") == beta)
                #expect(try await cards.search("deck:Default -deck:Focus") == alpha)

                try await cards.suspend(alpha)
                await #expect(throws: (any Error).self) { try await decks.fillFilteredDeck("Focus", alpha) }
            }
        }
    }

    /// A card is in one custom deck at a time. The one started last gets it.
    @Test func cardsOfAnotherCustomDeckComeToo() async throws {
        try await withScratchCollection("filtered-twice") { backend, _ in
            try await addNote("alpha", to: backend)
            try await addNote("beta", to: backend)
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let decks = DeckClient.liveValue, cards = CardClient.liveValue
                let alpha = try await cards.search("alpha"), beta = try await cards.search("beta")
                let home = try await decks.create("AnKing")
                try await cards.setDeck(alpha, home)
                _ = try await decks.fillFilteredDeck("Focus", alpha + beta)

                let session = try await decks.fillFilteredDeck("Session", alpha)
                #expect(try await cards.search("deck:Session") == alpha)
                #expect(try await cards.search("deck:Focus") == beta)
                try await decks.delete(session)
                #expect(try await cards.search("deck:AnKing") == alpha)
            }
        }
    }

    /// The delete dialog promises this.
    @Test func deletingAFilteredDeckReturnsItsCards() async throws {
        try await withScratchCollection("filtered-delete") { backend, _ in
            try await addNote("alpha", to: backend)
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let decks = DeckClient.liveValue, cards = CardClient.liveValue
                let alpha = try await cards.search("alpha")
                let home = try await decks.create("AnKing")
                try await cards.setDeck(alpha, home)

                let focus = try await decks.fillFilteredDeck("Focus", alpha)
                let card = try #require(try await SchedulerClient.liveValue.getQueuedCards(1).cards.first)
                try await backend.invoke(.answerReviewCard(cardId: card.card.id, rating: .easy, timeSpentMs: 1000, states: card.states))
                try await decks.delete(focus)

                #expect(try await cards.search("deck:AnKing -is:new") == alpha)
                #expect(try await decks.fetchTree().flattened().map(\.name).contains("Focus") == false)
            }
        }
    }
}
