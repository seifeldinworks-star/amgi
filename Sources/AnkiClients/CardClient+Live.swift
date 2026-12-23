//
//  CardClient+Live.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AnkiBackend
import AnkiKit
import AnkiProtoBridge
public import Dependencies
import DependenciesMacros
import Logging

private let logger = Logger(label: "com.ankiapp.card.client")

extension CardClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend

        return Self(
            fetchByNote: { noteId in
                let ids = try await backend.invoke(.cardIDsOfNote(id: noteId))
                var cards: [CardRecord] = []
                cards.reserveCapacity(ids.count)
                for id in ids {
                    cards.append(try await backend.invoke(.getCard(id: id)))
                }
                return cards
            },
            idsOfNotes: { noteIds in
                try await backendOffload { try noteIds.flatMap { try backend.invoke(.cardIDsOfNote(id: $0)) } }
            },
            search: { query in
                try await backend.invoke(.searchCardIds(query: query))
            },
            suspend: { cardIds in
                try await backend.invoke(.suspendCards(cardIds: cardIds))
            },
            unsuspend: { cardIds in
                try await backend.invoke(.restoreCards(cardIds: cardIds))
            },
            bury: { cardIds in
                try await backend.invoke(.buryCards(cardIds: cardIds))
            },
            flag: { cardIds, value in
                try await backend.invoke(.setFlag(cardIds: cardIds, flag: value))
            },
            setDeck: { cardIds, deckId in
                try await backend.invoke(.setDeck(cardIds: cardIds, deckId: deckId))
            },
            resetToNew: { cardId in
                try await backend.invoke(.scheduleCardsAsNew(cardIds: [cardId], log: true))
            },
            setDueDate: { cardId, days in
                try await backend.invoke(.setDueDate(cardIds: [cardId], days: days))
            },
            undoLast: {
                _ = try await backend.invoke(.undoLastAction)
            },
            getCardFlags: { cardId in
                let card = try await backend.invoke(.getCard(id: cardId))
                return UInt32(card.flags) & 0b111
            },
            hasUndoableAction: {
                try await backend.invoke(.hasUndoableAction)
            },
            removeCards: { cardIds in
                try await backend.invoke(.removeCards(cardIds: cardIds))
                logger.info("Removed \(cardIds.count) cards")
            }
        )
    }()
}
