//
//  MedicalSystemTests.swift
//  AnkiKitTests
//

import AnkiKit
import Foundation
import Testing

struct MedicalSorterTests {
    private func sort(_ tags: [String], deck: String? = nil) -> MedicalSorter.Result {
        var sorter = MedicalSorter()
        return sorter.sort(tags: tags, deckName: deck)
    }

    @Test(arguments: [
        (["#AK_Step1_v12::^Systems::Cardio::Murmurs", "#AK_Step1_v12::#FirstAid::04_Pathology"], MedicalSystem.cardiovascular),
        (["#AK_Step1_v12::#Pathoma::10_Gastrointestinal", "#AK_Step1_v12::#B&B::07_Gastroenterology"], .gastrointestinal),
        (["#AK_Step2_v12::#OME::Pediatrics", "#AK_Step1_v12::^Systems::Renal"], .renal),
        (["#Amgi::General::Neurology", "#AK_Step1_v12::^Systems::Renal"], .neurology),
        (["#AK_Step1_v12::#FirstAid::12_Neurology_and_Special_Senses::05_Ophthalmology::03_Glaucoma"], .eyesEarsNoseThroat),
        (["#AK_Step1_v12::#SketchyMicro::01_Bacteria"], .microbiology),
        (["Cardiology::Murmurs"], .cardiovascular),
    ])
    func tagsNameTheSystem(tags: [String], system: MedicalSystem) {
        #expect(sort(tags).systems.first == system)
    }

    @Test func aCardServesEverySystemThatSeveralBooksFileItUnder() {
        let systems = sort([
            "#AK_Step1_v12::#FirstAid::15_Repro::04_Pathology::20_Preeclampsia",
            "#AK_Step1_v12::#B&B::22_Repro::02_Pregnancy::07_Preeclampsia",
            "#AK_Step1_v12::#Bootcamp::Nephrology::12_Kidney_Injury", "#AK_Step1_v12::#Pathoma::12_Renal::03_Nephritic",
        ]).systems
        #expect(Array(systems.prefix(2)) == [.reproductive, .renal])
    }

    @Test func oneOddFilingDoesNotMoveACard() {
        let resources = ["#FirstAid::07_Cardiovascular", "#B&B::06_Cardio", "#Pathoma::08_Cardiac", "#Costanzo::Cardio"]
        let tags = (resources + ["#SketchyPath::03_Pulmonary"]).map { "#AK_Step1_v12::\($0)" }
        #expect(sort(tags).systems == [.cardiovascular])
    }

    @Test func aWordInsideAnotherSaysNothing() {
        #expect(sort(["#AK_Step1_v12::#Bootcamp::Neurology::02_Brainstem"]).systems == [.neurology])
        #expect(sort([], deck: "My Neurology").systems == [.neurology])
        #expect(sort(["#AK_Step1_v12::#Bootcamp::Endocrinology::06_Adrenal_Glands"]).systems == [.endocrine])
    }

    @Test(arguments: [
        ("Mehlman::HY Cardio", [MedicalSystem.cardiovascular], "HY Cardio"), ("USMLE::GI", [.gastrointestinal], "GI"),
        ("*Mehlmanmedical Repro/Obgyn", [.reproductive], "Mehlmanmedical Repro/Obgyn"),
        ("PHARM::Mehlmanmedical Pharm - Cardio - Mixed HY drugs", [.cardiovascular, .pharmacology], "Mixed HY drugs"),
    ])
    func theDeckNameHelpsACardWithoutTags(deck: String, systems: [MedicalSystem], topic: String) {
        let result = sort(["leech"], deck: deck)
        #expect(result.systems == systems)
        #expect(result.topics.map(\.name) == [topic])
    }

    @Test(arguments: ["Japanese::Core 2000", "Skin care words", "Blood Type Diet", "Girona"])
    func nothingIsGuessedWithoutASign(deck: String) {
        #expect(sort(["marked", "#AK_Step1_v12::#UWorld::Step::17247"], deck: deck).systems.isEmpty)
    }

    @Test func theTopicsAreNamedByTheBooks() {
        let topics = sort([
            "#AK_Step1_v12::#FirstAid::07_Cardiovascular::03_Physiology::11_Heart_murmurs::*Aortic",
            "#AK_Step1_v12::#FirstAid::07_Cardiovascular::03_Physiology", "#AK_Step1_v12::^Systems::Cardio::Pathology",
            "#AK_Step2_v12::#Subjects::Cardiology::04_Valvular_disease", "#AK_Step1_v12::^Systems::Cardio::BGadds",
            "#AK_Step1_v12::#FirstAid::07_Cardiovascular::04_Pathology::09_Shock",
        ]).topics
        #expect(topics.map(\.name) == ["Heart murmurs", "Shock"])
        #expect(topics.first?.systems == [.cardiovascular, .physiology])
    }

    @Test(arguments: [
        ("06_Drug_reactions-hematologic", "Drug reactions: hematologic"),
        ("06_Drug_reactions—hematologic", "Drug reactions: hematologic"),
        ("06_Drug_reactions_and_allergies", "Drug reactions and allergies"),
        ("06_Nonsteroidal_anti-inflammatory_drugs", "Nonsteroidal anti-inflammatory drugs"),
    ])
    func theSystemOfADrugReactionIsSetApart(tag: String, name: String) {
        let topics = sort(["#AK_Step1_v12::#FirstAid::05_Pharmacology::03_Toxicities::\(tag)"]).topics
        #expect(topics.map(\.name) == [name])
    }

    @Test func anotherBookNamesTheTopicOnlyWhenFirstAidDoesNot() {
        let topics = sort([
            "#AK_Step1_v12::^Systems::Cardio::Valves", "#AK_Step2_v12::#Subjects::Cardiology::04_Valvular_disease",
        ]).topics
        #expect(topics.map(\.name) == ["Valvular disease"])
    }

    @Test func theSkinAndTheMusclesShareAChapter() {
        let chapter = "#AK_Step1_v12::#FirstAid::11_Musculoskeletal_Skin_and_Connective_Tissue"
        #expect(sort(["\(chapter)::03_Derm::04_Psoriasis"]).systems == [.dermatology])
        #expect(sort(["\(chapter)::02_Pathology::30_Gout"]).systems == [.musculoskeletal])
    }

    @Test(arguments: MedicalSystem.allCases)
    func aPresetTagLeadsBackToItsSystem(system: MedicalSystem) {
        for track in MedicalTrack.allCases {
            let tags = [system.presetTag(for: track)]
            #expect(sort(tags).systems == [system])
            #expect(tags.map(MedicalTrack.init(tag:)) == [track])
        }
    }

    @Test func everythingThatIsNotForTheExamIsGeneral() {
        #expect(MedicalTrack(tag: "#AK_Step2_v12::#OME") == .usmle)
        #expect(MedicalTrack(tag: "leech") == nil)
        #expect(MedicalTrack.tracks(tags: [.usmle, .general], deckName: "") == [.usmle, .general])
        #expect(MedicalTrack.tracks(tags: [], deckName: "Mehlman::Cardio") == [.usmle])
        #expect(MedicalTrack.tracks(tags: [], deckName: "Ward") == [.general])
    }

    /// The votes of a resource are fractions, and sets of them have no order.
    @Test func aCardOnTheLineIsAlwaysSortedTheSame() {
        let found = Set((0..<300).map { round in
            func tag(_ resource: String, _ chapter: String) -> String { "#AK_Step1_v12::#\(resource)\(round)::\(chapter)" }
            var sorter = MedicalSorter()
            return sorter.sort(tags: [
                // Cardiology has 1/3 + 1/3 + 1/3 + 1/2 of the seven votes, just enough.
                tag("A", "Cardio"), tag("A", "Renal"), tag("A", "Pulm"),
                tag("B", "Cardio"), tag("B", "Neuro"), tag("B", "Derm"),
                tag("C", "Cardio"), tag("C", "Endocrine"), tag("C", "GI"),
                tag("D", "Cardio"), tag("D", "Psych"),
                tag("E", "Heme"), tag("F", "Heme"), tag("G", "Heme"),
            ], deckName: nil).systems
        })
        #expect(found == [[.hematology, .cardiovascular]])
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

    @Test func aSearchMadeOfTagsGivesItsNumbers() {
        let search = #"("tag:#AK\_Step1\_v12::#UWorld::Step::17247" OR tag:#AK_Step2_v12::#UWorld::Step::5604 OR tag:#AK_Step1_v12::#AMBOSS::aB3\_xY)"#
        #expect(QuestionBank.uworld.ids(in: search) == ["17247", "5604"])
        #expect(QuestionBank.amboss.ids(in: search) == ["aB3_xY"])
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
        #expect(log.solved.score == .init(solved: 3, correct: 2))
        #expect(log.solved.map(\.question) == ["1", "1", "2"])
        log.remove(bank: .amboss, question: "1")
        #expect(log.solved.score.accuracy == 1)
    }

    @Test func aQuestionCanBeDoneWithoutAResult() {
        var log = QuestionLog()
        log.record(answer(true, .renal), bank: .uworld, question: "1")
        log.markDone(["1", "2"], bank: .uworld)
        #expect(log.done == ["UWorld": ["2"]])
        #expect(log.isDone(bank: .uworld, question: "1") && log.isDone(bank: .uworld, question: "2"))
        #expect(!log.isDone(bank: .amboss, question: "2"))
        #expect(log.solved.count == 1)

        log.record(answer(false, nil), bank: .uworld, question: "2")
        #expect(log.done["UWorld"] == [])
        log.markDone(["3"], bank: .uworld)
        log.forgetDone(bank: .uworld)
        #expect(!log.isDone(bank: .uworld, question: "3") && log.isDone(bank: .uworld, question: "1"))
    }

    @Test func aLogFromBeforeQuestionsCouldBeDoneStillOpens() throws {
        let old = Data(#"{"answers":{"UWorld":{"1":{"c":true,"d":0}}}}"#.utf8)
        let log = try JSONDecoder().decode(QuestionLog.self, from: old)
        #expect(log.isDone(bank: .uworld, question: "1"))
        #expect(log.done.isEmpty)
    }

    @Test func theLogSurvivesSaving() throws {
        var log = QuestionLog()
        log.record(answer(true, .cardiovascular, day: 3), bank: .uworld, question: "17247")
        log.markDone(["5604"], bank: .uworld)
        #expect(try JSONDecoder().decode(QuestionLog.self, from: JSONEncoder().encode(log)) == log)
    }
}
