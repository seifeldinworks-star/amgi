//
//  MedicalStatsTests.swift
//  StatsFeatureTests
//

import AnkiClients
import AnkiKit
import ConcurrencyExtras
import Dependencies
import Foundation
import StatsCharts
@testable import StatsFeature
import Testing

@MainActor
struct MedicalStatsTests {
    @Test func theWeakestSystemsHaveEnoughAnswers() async {
        let model = withDependencies {
            $0.statsClient.fetchGraphs = { search, _ in
                var graphs = GraphsSnapshot()
                graphs.cardCounts.includingInactive.newCards = 6
                graphs.cardCounts.includingInactive.mature = 4
                // again, hard, good, easy
                if search == MedicalSystem.renal.search { graphs.buttons.allTime.mature = [15, 0, 15, 0] }
                if search == MedicalSystem.surgery.search { graphs.buttons.allTime.young = [5, 0, 0, 0] }
                if search == MedicalSystem.neurology.search { graphs.buttons.allTime.learning = [2, 0, 18, 0] }
                return graphs
            }
        } operation: { MedicalStatsModel() }
        await model.load(model.query(at: 1))

        #expect(model.rows.map(\.system) == MedicalSystem.allCases)
        #expect(model.rows.first?.cards == 10)
        #expect(model.rows.first?.started == 4)
        #expect(model.weakest.map(\.system) == [.renal, .neurology])
        #expect(model.weakest.first?.accuracy == 0.5)
    }

    @Test func aKnownQueryIsNotReadAgain() async {
        let reads = LockIsolated(0)
        let model = withDependencies {
            $0.statsClient.fetchGraphs = { _, _ in
                reads.withValue { $0 += 1 }
                return GraphsSnapshot()
            }
        } operation: { MedicalStatsModel() }
        await model.load(model.query(at: 1))
        model.track = .usmle
        await model.load(model.query(at: 1))
        model.track = nil
        await model.load(model.query(at: 1))
        #expect(reads.value == 2 * MedicalSystem.allCases.count)
        await model.load(model.query(at: 2))
        #expect(reads.value == 3 * MedicalSystem.allCases.count)
    }

    @Test func aQuestionTakesTheSystemOfMostOfItsCards() {
        func note(_ id: Int64, _ tags: String) -> NoteRecord {
            NoteRecord(id: NoteID(id), guid: "", mid: NotetypeID(1), mod: 0, tags: tags, fields: [])
        }
        let systems = AddQuestionsModel.systems(of: ["1", "2", "3"], bank: .uworld, in: [
            note(1, "#AK_Step1_v12::#UWorld::Step::1 #AK_Step1_v12::^Systems::Renal"),
            note(2, "#AK_Step1_v12::#UWorld::Step::1 #AK_Step1_v12::^Systems::Renal"),
            note(3, "#AK_Step1_v12::#UWorld::Step::1 #AK_Step1_v12::^Systems::Cardio"),
            note(4, "#AK_Step1_v12::#UWorld::COMLEX::2 #AK_Step1_v12::^Systems::Cardio"),
            note(5, "#AK_Step1_v12::#UWorld::Step::3"),
        ])
        #expect(systems == ["1": .renal])
    }

    @Test func savingWritesTheLogAndUnsuspends() async {
        let log = LockIsolated(QuestionLog())
        let unsuspended = LockIsolated<[CardID]>([])
        let model = withDependencies {
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.noteClient.search = { _, _ in [] }
            $0.noteClient.fetchAll = { _ in [] }
            $0.cardClient.search = { _ in [CardID(7)] }
            $0.cardClient.unsuspend = { ids in unsuspended.setValue(ids) }
            $0.questionLogClient.load = { log.value }
            $0.questionLogClient.save = { log.setValue($0) }
        } operation: { AddQuestionsModel() }
        model.text = "17247 5604"
        #expect(!model.canSave)
        await model.lookUp()
        model.systemOfUnknown = .renal
        model.unsuspendsCards = true
        await model.save(correct: false)

        #expect(log.value.scores() == [.renal: .init(solved: 2)])
        #expect(unsuspended.value == [CardID(7)])
        #expect(model.savedCount == 2)
        #expect(model.text.isEmpty)
    }
}
