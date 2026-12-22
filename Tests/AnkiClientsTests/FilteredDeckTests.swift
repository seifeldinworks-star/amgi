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
}
