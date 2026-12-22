//
//  AddNoteDefaultsTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import Dependencies
import Testing
@testable import BrowseFeature

@MainActor
struct AddNoteDefaultsTests {
    private nonisolated static let basic = NotetypeID(1)
    private nonisolated static let cloze = NotetypeID(2)
    private nonisolated static let occlusion = NotetypeID(3)

    private func loadedModel(
        remembering notetype: NotetypeID, in deck: DeckID = DeckID(10),
        preselected: DeckID? = nil, draft: AddNoteDraft? = nil
    ) async -> AddNoteModel {
        let model = withDependencies {
            $0.deckClient.fetchAll = {
                [
                    DeckInfo(id: DeckID(9), name: "A cram", isFiltered: true),
                    DeckInfo(id: DeckID(10), name: "Heart"),
                    DeckInfo(id: DeckID(11), name: "Lungs"),
                ]
            }
            $0.noteClient.defaultsForAdding = { AddingDefaults(deckID: $0 ?? deck, notetypeID: notetype) }
            $0.notetypesClient.listAll = {
                [
                    NotetypeNameId(id: Self.basic, name: "Basic"),
                    NotetypeNameId(id: Self.cloze, name: "Cloze"),
                    NotetypeNameId(id: Self.occlusion, name: "Image Occlusion"),
                ]
            }
            $0.notetypesClient.get = { id in
                Notetype(
                    id: id,
                    config: .init(originalStockKind: id == Self.occlusion ? .imageOcclusion : .basic)
                )
            }
        } operation: {
            AddNoteModel(preselectedDeckId: preselected, initialDraft: draft)
        }
        await model.loadData()
        return model
    }

    @Test func aNewNoteStartsWithWhatAnkiRemembers() async {
        let model = await loadedModel(remembering: Self.cloze, in: DeckID(11))
        #expect(model.selectedNotetypeId == Self.cloze)
        #expect(model.selectedDeckId == DeckID(11))
    }

    @Test func theDeckTheFormWasOpenedFromWins() async {
        let model = await loadedModel(remembering: Self.cloze, in: DeckID(11), preselected: DeckID(10))
        #expect(model.selectedDeckId == DeckID(10))
    }

    @Test func aDraftsNoteTypeWins() async {
        let model = await loadedModel(
            remembering: Self.cloze, draft: AddNoteDraft(notetypeID: Self.basic.rawValue)
        )
        #expect(model.selectedNotetypeId == Self.basic)
    }

    @Test func aFilteredDeckIsNotOffered() async {
        let model = await loadedModel(remembering: Self.basic, preselected: DeckID(9))
        #expect(model.decks.map(\.id) == [DeckID(10), DeckID(11)])
        #expect(model.selectedDeckId == DeckID(10))
    }

    @Test func imageOcclusionIsNotTheStart() async {
        let model = await loadedModel(remembering: Self.occlusion)
        #expect(model.selectedNotetypeId == Self.basic)
    }
}
