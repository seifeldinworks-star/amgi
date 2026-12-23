//
//  CardContextMenuModelTests.swift
//  AppSharedTests
//

import AnkiClients
import AnkiKit
@testable import AppShared
import Dependencies
import Foundation
import Testing

@MainActor
struct CardContextMenuModelTests {
    private let hubID = "9f1c2a44-0d5b-4e0e-8b55-2e4b1a6d7c10"

    @Test func aNoteFromAnkiHubOpensThere() async {
        let hubID = hubID
        let model = withDependencies {
            $0.noteClient.fetch = { id in
                // Only the first note came from AnkiHub.
                NoteRecord(
                    id: id, guid: "", mid: NotetypeID(5), mod: 0, tags: " marked ",
                    fields: ["Text", id == NoteID(1) ? hubID : ""]
                )
            }
            $0.notetypesClient.get = { id in
                Notetype(id: id, name: "AnKingOverhaul", fields: [.init(name: "Text"), .init(name: "ankihub_id")])
            }
            $0.cardClient.getCardFlags = { _ in 0 }
            $0.cardClient.hasUndoableAction = { false }
        } operation: { CardContextMenuModel() }

        await model.load(cardId: CardID(1), noteId: NoteID(1))
        #expect(model.ankiHubPage?.absoluteString == "https://app.ankihub.net/decks/notes/\(hubID)")
        #expect(model.isMarkedNote)
        await model.load(cardId: CardID(2), noteId: NoteID(2))
        #expect(model.ankiHubPage == nil)
    }
}
