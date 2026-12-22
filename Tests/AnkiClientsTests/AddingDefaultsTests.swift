//
//  AddingDefaultsTests.swift
//  AnkiClientsTests
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiProtoBridge
import Dependencies
import Testing

@Suite struct AddingDefaultsTests {
    @Test func eachDeckRemembersItsLastNoteType() async throws {
        try await withScratchCollection("adding-defaults") { backend, _ in
            let types = try await backend.invoke(.notetypeNames)
            let basic = try #require(types.first { $0.name == "Basic" }).id
            let cloze = try #require(types.first { $0.name == "Cloze" }).id
            try await withDependencies {
                $0.ankiBackend = backend
            } operation: {
                let notes = NoteClient.liveValue
                let heart = DeckID(1)
                let lungs = try await DeckClient.liveValue.create("Lungs")
                try await notes.add(cloze, ["{{c1::one}}", ""], [], heart)
                try await notes.add(basic, ["two", ""], [], lungs)

                #expect(try await notes.defaultsForAdding(heart) == AddingDefaults(deckID: heart, notetypeID: cloze))
                #expect(try await notes.defaultsForAdding(lungs) == AddingDefaults(deckID: lungs, notetypeID: basic))
                #expect(try await notes.defaultsForAdding(nil).notetypeID == basic)
            }
        }
    }
}
