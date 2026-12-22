//
//  CustomStudyLiveTests.swift
//  AnkiClientsTests
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiProtoBridge
import ConcurrencyExtras
import Dependencies
import Testing

/// The searches and limits on a real collection.
@Suite struct CustomStudyLiveTests {
    @Test func aSessionTakesTheCardsItsSearchFinds() async throws {
        try await withScratchCollection("custom-study") { backend, _ in
            for name in ["alpha", "beta", "gamma"] { try await addNote(name, to: backend) }
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let decks = DeckClient.liveValue, cards = CardClient.liveValue

                // Every kind is a search the engine understands.
                let kinds: [CustomStudy] = [
                    .forgotten(days: 1), .ahead(days: 3), .preview(days: 7), .leeches,
                    .tag("a::b", .due), .tag("a::b", .new), .tag("a::b", .all), .cram,
                ]
                for kind in kinds { _ = try await cards.search(kind.search(in: "Default")) }

                let session = try await decks.buildFilteredDeck(
                    "Session", CustomStudy.preview(days: 7).filtered(in: "Default", limit: 2)
                )
                #expect(try await cards.search("deck:Session").count == 2)

                // A second session takes the place of the first.
                let gamma = try await cards.search("gamma")
                let again = try await decks.buildFilteredDeck(
                    "Session", FilteredSearch(search: "gamma", limit: 10, order: .random, reschedules: false)
                )
                #expect(again == session)
                #expect(try await cards.search("deck:Session") == gamma)

                await #expect(throws: (any Error).self) {
                    try await decks.buildFilteredDeck("Session", CustomStudy.leeches.filtered(in: nil, limit: 10))
                }
            }
        }
    }

    @Test func aDailyLimitStaysWithItsDeck() async throws {
        try await withScratchCollection("new-limit") { backend, _ in
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let decks = DeckClient.liveValue
                let parent = try await decks.create("Step"), child = try await decks.create("Step::Heart")
                let other = try await decks.create("Other")
                func limit(_ deck: DeckID) async throws -> Int? {
                    try await decks.fetchDeckConfigContext(deck).currentDeck?.limits?.new
                }
                let preset = try await decks.getDeckConfig(parent).config.newPerDay

                let reports = LockIsolated(0)
                backend.onCardsChanged = { reports.withValue { $0 += 1 } }
                try await decks.setNewLimit(parent, preset + 20)
                #expect(reports.value == 1)
                #expect(try await limit(parent) == preset + 20)
                #expect(try await limit(child) == preset + 20)
                #expect(try await limit(other) == nil)
                #expect(try await decks.getDeckConfig(parent).config.newPerDay == preset)

                // Lowering the deck is enough: it already holds back its subdecks.
                try await decks.setNewLimit(parent, 5)
                #expect(try await limit(parent) == 5)
                #expect(try await limit(child) == preset + 20)

                await #expect(throws: (any Error).self) { try await decks.setNewLimit(DeckID(99), 5) }
            }
        }
    }
}
