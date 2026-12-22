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
    @Test func anotherPeriodIsCountedWithoutReadingAgain() async {
        let reads = LockIsolated(0)
        let model = withDependencies {
            $0.statsClient.studyData = {
                reads.withValue { $0 += 1 }
                return StudyData(cards: [], reviews: [])
            }
        } operation: { MedicalStatsModel() }
        await model.load(model.query(at: 1))
        model.track = .usmle
        model.period = .week
        await model.load(model.query(at: 1))
        #expect(model.report?.days == 7)
        #expect(reads.value == 1)
        await model.load(model.query(at: 2))
        #expect(reads.value == 2)
        #expect(!model.isLoading)
    }

    @Test func studyingBringsSuspendedCardsBackFirst() async {
        let calls = LockIsolated<[String]>([])
        let model = withDependencies {
            $0.cardClient.unsuspend = { ids in calls.withValue { $0.append("unsuspend \(ids.map(\.rawValue))") } }
            $0.deckClient.fillFilteredDeck = { name, ids in
                calls.withValue { $0.append("\(name) \(ids.map(\.rawValue))") }
                return DeckID(9)
            }
        } operation: { MedicalStatsModel() }
        let cards = [StudyData.Card(id: CardID(1), note: 0, isSuspended: true), .init(id: CardID(2), note: 0)]
        #expect(await model.prepareToStudy(cards, deckName: "Focus") == DeckID(9))
        #expect(calls.value == ["unsuspend [1]", "Focus [1, 2]"])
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

        #expect(log.value.solved.map(\.answer.system) == [.renal, .renal])
        #expect(unsuspended.value == [CardID(7)])
        #expect(model.savedCount == 2)
        #expect(model.text.isEmpty)
    }
}
