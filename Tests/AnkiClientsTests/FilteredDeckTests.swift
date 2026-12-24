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

                let focus = try await decks.fillFilteredDeck("Focus", alpha, .leastLikelyRemembered)
                #expect(try await cards.search("deck:Focus") == alpha)
                #expect(try await SchedulerClient.liveValue.getQueuedCards(5).cards.isEmpty == false)
                #expect(try await decks.fillFilteredDeck("Focus", beta, .leastLikelyRemembered) == focus)
                #expect(try await cards.search("deck:Focus") == beta)
                #expect(try await cards.search("deck:Default -deck:Focus") == alpha)

                try await cards.suspend(alpha)
                await #expect(throws: (any Error).self) { try await decks.fillFilteredDeck("Focus", alpha, .leastLikelyRemembered) }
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
                _ = try await decks.fillFilteredDeck("Focus", alpha + beta, .leastLikelyRemembered)

                let session = try await decks.fillFilteredDeck("Session", alpha, .leastLikelyRemembered)
                #expect(try await cards.search("deck:Session") == alpha)
                #expect(try await cards.search("deck:Focus") == beta)
                try await decks.delete(session)
                #expect(try await cards.search("deck:AnKing") == alpha)
            }
        }
    }

    /// Your Session plans which card comes when.
    @Test func aListOfCardsIsShownInItsOrder() async throws {
        try await withScratchCollection("filtered-order") { backend, _ in
            for front in ["a", "b", "c", "d", "e", "f", "g", "h"] { try await addNote(front, to: backend) }
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let decks = DeckClient.liveValue, cards = CardClient.liveValue, scheduler = SchedulerClient.liveValue
                func shown() async throws -> [CardID] {
                    try await scheduler.getQueuedCards(20).cards.map(\.card.id)
                }
                func answerFirst(_ rating: Rating) async throws -> CardID {
                    let card = try #require(try await scheduler.getQueuedCards(1).cards.first)
                    try await scheduler.answerReviewCard(card.card.id, rating, 1000, card.states)
                    return card.card.id
                }

                // One card in a learning step of two days, four reviews, three new ones.
                let home = DeckID(1)
                var preset = try await decks.getDeckConfig(home)
                preset.config.learnSteps = [2880]
                try await decks.selectDeckPreset(home, preset, false)
                try await decks.setCurrent(home)
                let learning = try await answerFirst(.again)
                let others = try await cards.search("is:new").sorted { $0.rawValue < $1.rawValue }
                try #require(others.count == 7)
                for card in others.prefix(4) { try await cards.setDueDate(card, "0") }

                // A new card between the reviews: that of a missed question.
                let plan = [others[2], others[5], others[0], learning, others[3], others[1], others[6], others[4]]
                let session = try await decks.fillFilteredDeck("Session", plan, .listed)
                #expect(try await shown() == plan)

                // The next step of a forgotten card is minutes away, so the others go first.
                #expect(try await answerFirst(.again) == plan[0])
                try await decks.setCurrent(home)
                try await decks.setCurrent(session)
                #expect(try await shown() == plan.dropFirst() + [plan[0]])

                #expect(try await decks.rebuildFilteredDeck(session) == plan.count)
                #expect(try await shown() == plan)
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

                let focus = try await decks.fillFilteredDeck("Focus", alpha, .leastLikelyRemembered)
                let card = try #require(try await SchedulerClient.liveValue.getQueuedCards(1).cards.first)
                try await backend.invoke(.answerReviewCard(cardId: card.card.id, rating: .easy, timeSpentMs: 1000, states: card.states))
                try await decks.delete(focus)

                #expect(try await cards.search("deck:AnKing -is:new") == alpha)
                #expect(try await decks.fetchTree().flattened().map(\.name).contains("Focus") == false)
            }
        }
    }
}
