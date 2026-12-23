//
//  QuestionListTests.swift
//  AnkiKitTests
//

import AnkiKit
import Foundation
import Testing

struct QuestionListTests {
    private let data = StudyData(
        tags: [
            "#AK_Step1_v12::#UWorld::Step::17247", "#AK_Step1_v12::#UWorld::Step::5604",
            "#AK_Step2_v12::#UWorld::Step::17247", "#AK_Step1_v12::#UWorld::COMLEX::5604",
            "#AK_Step1_v12::#AMBOSS::0jae_4", "#AK_Step1_v12::^Systems::Renal", "#AK_Step1_v12::^Systems::Cardio",
        ],
        notes: [
            .init(id: NoteID(1), tags: [0, 2, 5]), .init(id: NoteID(2), tags: [1, 4, 5]),
            .init(id: NoteID(3), tags: [0, 6]), .init(id: NoteID(4), tags: [0, 3, 5]),
        ],
        cards: [
            .init(id: CardID(10), note: 0, isStarted: false), .init(id: CardID(20), note: 1, isStarted: true),
            .init(id: CardID(30), note: 2, isStarted: true),
        ]
    )
    private let all: Set<NoteID> = [NoteID(1), NoteID(2), NoteID(3), NoteID(4)]

    @Test func theQuestionBehindMostNotesComesFirst() {
        let list = QuestionList(data, notes: all)
        #expect(Set(list.groups.keys) == [
            .init(bank: .uworld, exam: .step1), .init(bank: .uworld, exam: .step2), .init(bank: .amboss, exam: .step1),
        ])
        #expect(list.groups[.init(bank: .uworld, exam: .step1)] == [
            .init(id: "17247", notes: 3, system: .renal), .init(id: "5604", notes: 1, system: .renal),
        ])
        #expect(list.groups[.init(bank: .amboss, exam: .step1)]?.map(\.id) == ["0jae_4"])
    }

    @Test func onlyTheChosenNotesCount() {
        let list = QuestionList(data, notes: [NoteID(3)])
        #expect(list.groups == [
            .init(bank: .uworld, exam: .step1): [.init(id: "17247", notes: 1, system: .cardiovascular)],
        ])
    }

    @Test func cardsNeverSeenCanBeLeftOut() {
        let list = QuestionList(data, notes: all, onlyStarted: true)
        #expect(list.groups[.init(bank: .uworld, exam: .step1)]?.map(\.notes) == [1, 1])
        #expect(list.groups[.init(bank: .uworld, exam: .step2)] == nil)
    }

    private static let tags: [(tag: String, bank: QuestionBank, question: String?)] = [
        ("#AK_Step1_v12::#UWorld::Step::17247", .uworld, "17247"),
        ("#AK_Step3_v12::#UWorld::5604", .uworld, "5604"),
        ("#AK_Step1_v11::#UWorld::*::5604", .uworld, "5604"),
        ("#AK_Step1_v12::#AMBOSS::-aaDMQ", .amboss, "-aaDMQ"),
        ("#AK_Step1_v12::#UWorld::COMLEX::5604", .uworld, nil),
        ("#AK_Step1_v12::#UWorld::Self_Assessment::12", .uworld, nil),
        ("#AK_Step1_v12::#UWorld::Cardiology", .uworld, nil),
        ("#AK_Step1_v12::#NBME::14", .nbme, nil),
    ]

    @Test(arguments: tags)
    func aTagStandsForAQuestionOrNot(tag: String, bank: QuestionBank, question: String?) {
        #expect(bank.question(in: tag) == question)
    }
}

struct PastedSearchTests {
    @Test func aLongListBecomesOneTerm() {
        #expect(PastedSearch.search(in: "nid:1494 OR nid:1495 or nid:1496") == "nid:1494,1495,1496")
        #expect(PastedSearch.search(in: "(nid:1,2 OR nid:3)\n") == "nid:1,2,3")
        #expect(PastedSearch.search(in: "cid:7") == "cid:7")
    }

    @Test func anythingElseIsRunAsItIs() {
        #expect(PastedSearch.search(in: "nid:1 -is:suspended") == "nid:1 -is:suspended")
        #expect(PastedSearch.search(in: "nid:1 OR cid:2") == "nid:1 OR cid:2")
    }

    @Test func questionNumbersAreNoSearch() {
        #expect(PastedSearch.search(in: "17247, 5604") == nil)
        #expect(PastedSearch.search(in: "tag:#AK_Step1_v12::#UWorld::Step::17247") == nil)
    }
}

struct AnkiHubTests {
    private let id = "9F1C2A44-0D5B-4E0E-8B55-2E4B1A6D7C10"

    private func note(_ fields: [String]) -> NoteRecord {
        NoteRecord(id: NoteID(1), guid: "", mid: NotetypeID(1), mod: 0, fields: fields)
    }

    @Test func theMarkOfTheAddOnLeadsToThePageOfTheNote() {
        let marked = note(["Text", id.lowercased()])
        #expect(AnkiHub.mayKnow(marked))
        #expect(AnkiHub.page(of: marked, fieldNames: ["Text", "ankihub_id"])?.absoluteString
            == "https://app.ankihub.net/decks/notes/\(id.lowercased())")
        #expect(AnkiHub.page(of: marked, fieldNames: ["Text", "Source"]) == nil)
    }

    @Test func aNoteOfOnesOwnHasNoPage() {
        #expect(!AnkiHub.mayKnow(note(["Text", ""])))
        #expect(AnkiHub.page(of: note(["Text", ""]), fieldNames: ["Text", "ankihub_id"]) == nil)
        #expect(AnkiHub.page(of: note(["Text", "../login"]), fieldNames: ["Text", "ankihub_id"]) == nil)
    }
}
