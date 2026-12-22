//
//  BatchTagModelTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import ConcurrencyExtras
import Dependencies
import Foundation
import Testing
@testable import BrowseFeature

@Suite("BatchTagModel")
@MainActor
struct BatchTagModelTests {
    private struct Change: Equatable {
        let verb: String
        let tags: String
        let notes: Set<NoteID>
    }

    private let changes = LockIsolated<[Change]>([])

    private func loadedModel(failing: Bool = false) async -> BatchTagModel {
        let changes = changes
        let model = withDependencies {
            $0.tagClient.getAllTags = { ["n5", "heart::valves", "vocab", "heart"] }
            $0.tagClient.addTagToNotes = { tags, ids in
                if failing { throw CocoaError(.fileReadUnknown) }
                changes.withValue { $0.append(Change(verb: "add", tags: tags, notes: Set(ids))) }
            }
            $0.tagClient.removeTagFromNotes = { tags, ids in
                changes.withValue { $0.append(Change(verb: "remove", tags: tags, notes: Set(ids))) }
            }
            $0.noteClient.fetchAll = { _ in
                [
                    NoteRecord(id: NoteID(1), guid: "a", mid: NotetypeID(1), mod: 0, tags: " vocab heart ", fields: []),
                    NoteRecord(id: NoteID(2), guid: "b", mid: NotetypeID(1), mod: 0, tags: " heart ", fields: []),
                ]
            }
        } operation: {
            BatchTagModel(noteIDs: [NoteID(1), NoteID(2)])
        }
        await model.loadTags()
        return model
    }

    @Test("adding offers every tag and changes all notes in one step")
    func addsInOneStep() async {
        let model = await loadedModel()
        #expect(model.shownTags == ["heart", "heart::valves", "n5", "vocab"])
        model.toggle("vocab")
        model.addNewTag(" exam week2 ")
        #expect(model.allTags.contains("week2"))

        #expect(await model.apply())
        #expect(changes.value == [Change(verb: "add", tags: "exam vocab week2", notes: [NoteID(1), NoteID(2)])])
    }

    @Test("removing offers only the tags the notes carry")
    func removesCarriedTags() async {
        let model = await loadedModel()
        model.toggle("n5")
        model.mode = .remove
        #expect(model.checkedTags.isEmpty)
        #expect(model.shownTags == ["heart", "vocab"])
        model.toggle("heart")

        #expect(await model.apply())
        #expect(changes.value == [Change(verb: "remove", tags: "heart", notes: [NoteID(1), NoteID(2)])])
    }

    @Test("a failed change is reported and keeps the choice")
    func failureKeepsChoice() async {
        let model = await loadedModel(failing: true)
        model.toggle("vocab")
        #expect(await model.apply() == false)
        #expect(model.errorMessage != nil)
        #expect(model.checkedTags == ["vocab"])
    }
}
