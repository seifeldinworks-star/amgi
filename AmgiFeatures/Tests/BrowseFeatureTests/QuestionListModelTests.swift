//
//  QuestionListModelTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import ConcurrencyExtras
import Dependencies
import Foundation
import Testing
@testable import BrowseFeature

@MainActor
struct QuestionListModelTests {
    /// 45 UWorld questions for Step 1, one of them for Step 2 as well, and one of AMBOSS.
    private func makeModel(
        log: LockIsolated<QuestionLog> = LockIsolated(QuestionLog()), onlyStarted: Bool = false
    ) -> QuestionListModel {
        let numbers = (100..<145).map { "#AK_Step1_v12::#UWorld::Step::\($0)" }
        let tags = numbers + [
            "#AK_Step2_v12::#UWorld::Step::100", "#AK_Step1_v12::#AMBOSS::0jae_4", "#AK_Step1_v12::^Systems::Renal",
        ]
        let data = StudyData(
            tags: tags,
            notes: [
                .init(id: NoteID(1), tags: ArraySlice(0..<46)), .init(id: NoteID(2), tags: [46, 47]),
                .init(id: NoteID(3), tags: [3]),
            ],
            cards: [.init(id: CardID(1), note: 0, isStarted: false), .init(id: CardID(2), note: 1)]
        )
        return withDependencies {
            $0.noteClient.search = { _, _ in [NoteID(1), NoteID(2)] }
            $0.statsClient.studyData = { data }
            $0.questionLogClient.load = { log.value }
            $0.questionLogClient.save = { log.setValue($0) }
        } operation: { QuestionListModel(search: "deck:AnKing", onlyStarted: onlyStarted) }
    }

    @Test func aPortionIsCopiedTheWayUWorldTakesIt() async {
        let model = makeModel()
        await model.load()
        #expect(model.state == .loaded)
        #expect(model.banks == [.uworld, .amboss])
        #expect(model.exams == [.step1, .step2])
        #expect(model.shownExam == .step1)
        #expect(model.next.count == 40)
        #expect(model.copy().hasPrefix("100,101,102,"))
        #expect(model.isCopied)

        model.portion = 10
        #expect(!model.isCopied)
        model.portion = .max
        #expect(model.next.count == 45)
        model.exam = .step2
        #expect(model.copy() == "100")
    }

    @Test func whatIsMarkedAsDoneMakesRoomForTheNext() async {
        let log = LockIsolated(QuestionLog())
        let model = makeModel(log: log)
        await model.load()
        _ = model.copy()
        await model.markDone()
        #expect(log.value.done["UWorld"]?.count == 40)
        #expect(model.next == ["140", "141", "142", "143", "144"])
        #expect(!model.isCopied)

        model.hidesDone = false
        #expect(model.next.first == "100")
        await model.forgetDone()
        #expect(model.remaining.count == 45)
        #expect(log.value.done.isEmpty)
    }

    @Test func aBankWithoutQuestionsGivesWayToOneThatHasSome() async {
        let model = makeModel(onlyStarted: true)
        await model.load()
        #expect(model.bank == .uworld)
        #expect(model.shownBank == .amboss)
        #expect(model.next == ["0jae_4"])
        #expect(model.systems.map(\.system) == [.renal])

        model.onlyStarted = false
        await model.count()
        #expect(model.shownBank == .uworld)
    }

    @Test func aFailureIsShown() async {
        let model = withDependencies {
            $0.noteClient.search = { _, _ in throw CocoaError(.fileReadUnknown) }
        } operation: { QuestionListModel(search: "") }
        await model.load()
        if case .failed = model.state {} else { Issue.record("expected a failed state") }
    }
}
