//
//  StatsLiveTests.swift
//  AnkiProtoBridgeTests
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import Foundation
import Testing
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend

@Suite struct StatsLiveTests {
    @Test func graphs_countsTheCardsThatExist() throws {
        try withScratchCollection("stats") { backend, _ in
            let empty = try backend.invoke(.graphs(search: "deck:*", days: 31))
            #expect(empty.cardCounts.includingInactive.newCards == 0)

            let names = try backend.invoke(.notetypeNames)
            let reversed = try #require(names.first { $0.name == "Basic (and reversed card)" })
            var note = try backend.invoke(.newNote(notetypeId: reversed.id))
            note.fields[0] = "front"
            note.fields[1] = "back"
            try backend.invoke(.addNote(template: note, deckId: DeckID(1)))

            let populated = try backend.invoke(.graphs(search: "deck:*", days: 31))
            #expect(populated.cardCounts.includingInactive.newCards == 2)
            #expect(populated.today.answerCount == 0, "nothing has been answered yet")

            #expect(populated.rolloverHour == 4)
        }
    }

    @Test func cardInfo_tellsACardsWholeStory() throws {
        try withScratchCollection("card-info") { backend, _ in
            let basic = try #require(try backend.invoke(.notetypeNames).first { $0.name == "Basic" })
            var note = try backend.invoke(.newNote(notetypeId: basic.id))
            note.fields = ["front", "back"]
            try backend.invoke(.addNote(template: note, deckId: DeckID(1)))
            let added = try #require(try backend.invoke(.getQueuedCards(fetchLimit: 1)).cards.first)

            let new = try backend.invoke(.cardInfo(added.card.id))
            #expect(new.note == added.card.nid)
            #expect(new.deck == "Default")
            #expect(new.notetype == "Basic")
            #expect(new.template == "Card 1")
            #expect(new.due == nil)
            #expect(new.position != nil)
            #expect(new.history.isEmpty)
            #expect(abs(new.added.timeIntervalSinceNow) < 60)

            for rating in [Rating.again, .easy] {
                let queued = try #require(try backend.invoke(.getQueuedCards(fetchLimit: 1)).cards.first)
                try backend.invoke(.answerReviewCard(
                    cardId: queued.card.id, rating: rating, timeSpentMs: 1500, states: queued.states
                ))
            }
            let studied = try backend.invoke(.cardInfo(added.card.id))
            #expect(studied.history.map(\.rating) == [.easy, .again], "newest first")
            #expect(studied.history.allSatisfy { $0.kind == .learning && $0.secondsTaken == 1.5 })
            #expect(studied.reviews == 2)
            #expect(studied.position == nil)
            #expect(studied.intervalDays > 0)
            #expect(try #require(studied.due) > .now)
            #expect(try #require(studied.history.first).interval == studied.intervalDays * 86_400)
            #expect(studied.memory == nil, "FSRS is off")
        }
    }

    @Test func graphs_honoursTheSearch() throws {
        try withScratchCollection("stats-search") { backend, _ in
            let names = try backend.invoke(.notetypeNames)
            let basic = try #require(names.first { $0.name == "Basic" })
            var note = try backend.invoke(.newNote(notetypeId: basic.id))
            note.fields[0] = "front"
            note.fields[1] = "back"
            try backend.invoke(.addNote(template: note, deckId: DeckID(1)))

            #expect(try backend.invoke(.graphs(search: "deck:Default", days: 31))
                .cardCounts.includingInactive.newCards == 1)
            #expect(try backend.invoke(.graphs(search: "deck:NoSuchDeck", days: 31))
                .cardCounts.includingInactive.newCards == 0)
        }
    }
}
