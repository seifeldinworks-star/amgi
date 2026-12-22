//
//  QuestionSearchTests.swift
//  AnkiClientsTests
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiProtoBridge
import Dependencies
import Testing

@Suite struct QuestionSearchTests {
    @Test func theEngineRunsTheSearchesForQuestionsAndAnkiHub() async throws {
        try await withScratchCollection("questions") { backend, _ in
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let notes = NoteClient.liveValue, notetypes = NotetypesClient.liveValue
                try await addNote("own", to: backend)
                #expect(try await notes.search(AnkiHub.search, nil).isEmpty)

                let id = try #require(try await backend.invoke(.notetypeNames).first { $0.name == "Basic" }?.id)
                var basic = try await notetypes.get(id)
                basic.fields.append(.init(name: "ankihub_id"))
                try await notetypes.update(basic)
                #expect(try await notes.search(AnkiHub.search, nil).isEmpty)

                var note = try await backend.invoke(.newNote(notetypeId: id))
                note.fields = ["shared", "Back", "9f1c2a44-0d5b-4e0e-8b55-2e4b1a6d7c10"]
                note.tags = ["#AK_Step1_v12::#AMBOSS::0jae_4", "#AK_Step1_v12::#UWorld::Step::17247"]
                try await backend.invoke(.addNote(template: note, deckId: DeckID(1)))

                let shared = try await notes.search("shared", nil)
                #expect(shared.count == 1)
                #expect(try await notes.search(AnkiHub.search, nil) == shared)
                #expect(try await notes.search(QuestionBank.uworld.search(ids: ["5604", "17247"]), nil) == shared)
                #expect(try await notes.search(QuestionBank.amboss.search(ids: ["0jae_4"]), nil) == shared)

                // More than the engine takes as terms of their own.
                let many = (1...1500).map { "nid:\($0)" } + shared.map { "nid:\($0.rawValue)" }
                let pasted = try #require(PastedSearch.search(in: many.joined(separator: " OR ")))
                #expect(try await notes.search(pasted, nil) == shared)
            }
        }
    }
}
