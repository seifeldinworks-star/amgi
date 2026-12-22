//
//  MedicalSystemTests.swift
//  AnkiKitTests
//

import AnkiKit
import Foundation
import Testing

struct MedicalSystemTests {
    @Test(arguments: [
        (["#AK_Step1_v12::^Systems::Cardio::Murmurs", "#AK_Step1_v12::#FirstAid::04_Pathology"], MedicalSystem.cardiovascular),
        (["#AK_Step1_v12::#Pathoma::10_Gastrointestinal", "#AK_Step1_v12::#B&B::07_Gastroenterology"], .gastrointestinal),
        (["#AK_Step2_v12::#OME::Pediatrics", "#AK_Step1_v12::^Systems::Renal"], .renal),
        (["#Amgi::General::Neurology", "#AK_Step1_v12::^Systems::Renal"], .neurology),
    ])
    func tagsNameTheSystem(tags: [String], system: MedicalSystem) {
        #expect(MedicalSystem.main(tags: tags, deckName: nil) == system)
    }

    @Test(arguments: [
        ("Mehlman::HY Cardio", MedicalSystem.cardiovascular), ("USMLE::GI", .gastrointestinal),
        ("Mehlman HY Pulmonary", .respiratory),
    ])
    func theDeckNameHelpsACardWithoutTags(deck: String, system: MedicalSystem) {
        #expect(MedicalSystem.main(tags: ["leech"], deckName: deck) == system)
    }

    @Test func nothingIsGuessedWithoutASign() {
        #expect(MedicalSystem.main(tags: ["marked"], deckName: "Japanese::Core 2000") == nil)
    }

    @Test(arguments: MedicalSystem.allCases)
    func aPresetTagLeadsBackToItsSystem(system: MedicalSystem) {
        for track in MedicalTrack.allCases {
            #expect(MedicalSystem.main(tags: [system.presetTag(for: track)], deckName: nil) == system)
        }
    }
}

struct QuestionBankTests {
    @Test func theTagsNameTheQuestions() {
        let sources = QuestionBank.sources(in: [
            "#AK_Step1_v12::#UWorld::Step::17247", "#AK_Step1_v12::#UWorld::Step::5604",
            "#AK_Step2_v12::#AMBOSS::aB3_xY", "#AK_Step1_v12::#NBME::Form14::Section_1", "marked",
        ])
        #expect(sources.map(\.bank) == [.uworld, .amboss, .nbme])
        #expect(sources.map(\.questions) == [["5604", "17247"], ["aB3_xY"], ["Form14 Section 1"]])
    }

    @Test func aPastedListGivesItsNumbersOnce() {
        #expect(QuestionBank.uworld.ids(in: "17247, 5604\n102204;17247") == ["17247", "5604", "102204"])
        #expect(QuestionBank.amboss.ids(in: "aB3_xY AB3_xY, no") == ["aB3_xY", "AB3_xY"])
    }

    @Test func comlexNumbersAreOtherQuestions() {
        #expect(QuestionBank.uworld.id(in: "#AK_Step1_v12::#UWorld::Step::17247") == "17247")
        #expect(QuestionBank.uworld.id(in: "#AK_Step1_v12::#UWorld::COMLEX::17247") == nil)
        #expect(QuestionBank.uworld.id(in: "#AK_Step2_v12::#AMBOSS::aB3_xY") == nil)
    }
}

struct QuestionLogTests {
    private func answer(_ correct: Bool, _ system: MedicalSystem?, day: Double = 0) -> QuestionLog.Answer {
        .init(isCorrect: correct, date: Date(timeIntervalSince1970: day * 86400), system: system)
    }

    @Test func aQuestionCountsOnceWithItsLastAnswer() {
        var log = QuestionLog()
        log.record(answer(false, .renal), bank: .uworld, question: "1")
        log.record(answer(true, .renal, day: 9), bank: .uworld, question: "1")
        log.record(answer(false, .renal, day: 9), bank: .amboss, question: "1")
        log.record(answer(true, nil), bank: .uworld, question: "2")
        #expect(log.scores() == [.renal: .init(solved: 2, correct: 1), nil: .init(solved: 1, correct: 1)])
        log.remove(bank: .amboss, question: "1")
        #expect(log.scores()[.renal]?.accuracy == 1)
    }

    @Test func theLogSurvivesSaving() throws {
        var log = QuestionLog()
        log.record(answer(true, .cardiovascular, day: 3), bank: .uworld, question: "17247")
        #expect(try JSONDecoder().decode(QuestionLog.self, from: JSONEncoder().encode(log)) == log)
    }
}
