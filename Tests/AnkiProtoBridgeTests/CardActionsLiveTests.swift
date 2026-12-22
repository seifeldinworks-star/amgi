//
//  CardActionsLiveTests.swift
//  AnkiProtoBridgeTests
//
//  Created by Vladimir Gusev on 31.08.2026.
//

import Synchronization
import Testing
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend

/// Live check for `cardIDsOfNote` / `suspendCards` / `buryCards` against the
/// real Rust backend. Their method IDs are derived by counting rpcs in the
/// .proto service blocks, and a miscount dispatches to a *different* method
/// rather than failing — only a round-trip against the backend catches that.
@Suite struct CardActionsLiveTests {
    @Test func a_write_reports_that_cards_changed_and_a_read_or_a_failure_does_not() throws {
        try withScratchCollection("card-actions-report") { backend, _ in
            let reports = Mutex(0)
            backend.onCardsChanged = { reports.withLock { $0 += 1 } }
            func reported(_ work: () throws -> Void) rethrows -> Bool {
                let before = reports.withLock { $0 }
                try work()
                return reports.withLock { $0 } == before + 1
            }

            let basic = try #require(try backend.invoke(.notetypeNames).first { $0.name == "Basic" })
            var template = try backend.invoke(.newNote(notetypeId: basic.id))
            template.fields[0] = "front"
            #expect(try reported { try backend.invoke(.addNote(template: template, deckId: DeckID(1))) })

            let queued = try backend.invoke(.getQueuedCards(fetchLimit: 1))
            let card = try #require(queued.cards.first)
            #expect(try !reported { _ = try backend.invoke(.deckTree()) })
            #expect(try !reported {
                try backend.invoke(.answerReviewCard(
                    cardId: card.card.id, rating: .good, timeSpentMs: 1000, states: card.states
                ))
            }, "a review reports once, when it ends")
            #expect(try reported { try backend.invoke(.suspendCards(cardIds: [card.card.id])) })
            let notes = [card.card.nid]
            #expect(try reported { try backend.invoke(.addNoteTags(noteIds: notes, tags: "a b")) })
            #expect(try reported { try backend.invoke(.removeNoteTags(noteIds: notes, tags: "b")) })
            #expect(try reported { try backend.invoke(.renameTags(oldPrefix: "a", newPrefix: "c")) })
            #expect(try reported { try backend.invoke(.removeTags(name: "c")) })
            #expect(try reported { try backend.invoke(.removeNotes(ids: notes)) })
            #expect(!reported { try? backend.invoke(.renameDeck(deckId: DeckID(404), newName: "x")) })
        }
    }

    @Test func cardsOfNote_then_suspend_then_bury() throws {
        try withScratchCollection("card-actions") { backend, _ in
            let names = try backend.invoke(.notetypeNames)
            let reversed = try #require(names.first { $0.name == "Basic (and reversed card)" })
            var template = try backend.invoke(.newNote(notetypeId: reversed.id))
            try #require(template.fields.count >= 2)
            template.fields[0] = "front"
            template.fields[1] = "back"
            try backend.invoke(.addNote(template: template, deckId: DeckID(1)))

            let queued: QueuedCardsResult = try backend.invoke(.getQueuedCards(fetchLimit: 1))
            let noteId = try #require(queued.cards.first?.card.nid)

            let cardIds = try backend.invoke(.cardIDsOfNote(id: noteId))
            try #require(cardIds.count == 2)
            for id in cardIds {
                #expect(try backend.invoke(.getCard(id: id)).nid == noteId)
            }

            // CardQueue: 0 = new, -1 = suspended, -3 = user-buried.
            #expect(try backend.invoke(.getCard(id: cardIds[0])).queue == 0)

            try backend.invoke(.suspendCards(cardIds: [cardIds[0]]))
            #expect(try backend.invoke(.getCard(id: cardIds[0])).queue == -1)
            #expect(try backend.invoke(.getCard(id: cardIds[1])).queue == 0)

            try backend.invoke(.buryCards(cardIds: [cardIds[1]]))
            #expect(try backend.invoke(.getCard(id: cardIds[1])).queue == -3)

            #expect(try backend.invoke(.searchCardIds(query: "is:suspended")) == [cardIds[0]])
            try backend.invoke(.restoreCards(cardIds: cardIds))
            #expect(try backend.invoke(.searchCardIds(query: "is:suspended")).isEmpty)
            #expect(try backend.invoke(.getCard(id: cardIds[0])).queue == 0)
            #expect(try backend.invoke(.getCard(id: cardIds[1])).queue == 0)
        }
    }

    /// The behaviour the whole re-queue design rests on: a card that is taken out
    /// of study is simply absent from the *next* gathering, the counts are
    /// derived from that same gathering so they drop with it, and the collection
    /// undo stack is the only way back — nothing in the wrapped surface
    /// un-suspends one card.
    @Test func suspended_cards_leave_the_next_gather_and_the_counts_drop_with_them() throws {
        try withScratchCollection("card-actions-requeue") { backend, _ in
            let names = try backend.invoke(.notetypeNames)
            let reversed = try #require(names.first { $0.name == "Basic (and reversed card)" })
            var template = try backend.invoke(.newNote(notetypeId: reversed.id))
            try #require(template.fields.count >= 2)
            template.fields[0] = "front"
            template.fields[1] = "back"
            try backend.invoke(.addNote(template: template, deckId: DeckID(1)))

            let start = try backend.invoke(.getQueuedCards(fetchLimit: 200))
            let noteId = try #require(start.cards.first?.card.nid)
            let cardIds = try backend.invoke(.cardIDsOfNote(id: noteId))
            try #require(cardIds.count == 2)
            #expect(start.cards.count == 2)
            #expect(start.newCount == 2)
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 2)

            // Card-scope: the sibling of the same note stays queued.
            try backend.invoke(.suspendCards(cardIds: [cardIds[0]]))
            let afterCard = try backend.invoke(.getQueuedCards(fetchLimit: 200))
            #expect(Set(afterCard.cards.map { $0.card.id }) == Set([cardIds[1]]))
            #expect(afterCard.newCount == 1)
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 1)

            // Note-scope, as `CardContextMenuModel.suspendNote` runs it: every
            // remaining card of the note goes in one step.
            let siblings = cardIds.filter { $0 != cardIds[0] }
            try backend.invoke(.suspendCards(cardIds: siblings))
            let drained = try backend.invoke(.getQueuedCards(fetchLimit: 200))
            #expect(drained.cards.isEmpty)
            #expect(drained.newCount == 0)
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 0)

            // Undo is what recovery looks like today, and the card returns where
            // it would have been — which is why suspending is not a grade.
            #expect(try backend.invoke(.hasUndoableAction))
            _ = try backend.invoke(.undoLastAction)
            let restored = try backend.invoke(.getQueuedCards(fetchLimit: 200))
            #expect(Set(restored.cards.map { $0.card.id }) == Set(siblings))
        }
    }
}
