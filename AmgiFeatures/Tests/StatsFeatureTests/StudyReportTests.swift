//
//  StudyReportTests.swift
//  StatsFeatureTests
//

import AnkiKit
import AppCore
import Foundation
import StatsCharts
@testable import StatsFeature
import Testing

struct StudyReportTests {
    /// A collection where every note has one card.
    private struct Notes {
        var data = StudyData(decks: ["AnKing", "Spanish::Verbs"])
        private var places: [String: Int] = [:]

        /// Adds a card with `right` and `wrong` answers `daysAgo`.
        @discardableResult
        mutating func add(
            _ tags: [String], deck: Int = 0, right: Int = 0, wrong: Int = 0, daysAgo: Int = 0, recall: Double? = nil,
            isStarted: Bool = true, isSuspended: Bool = false, isDue: Bool = false, lapses: Int = 0
        ) -> Int {
            let start = data.tags.count
            data.tags += tags
            data.notes.append(.init(id: NoteID(Int64(100 + data.notes.count)), tags: Array(data.tags.indices)[start...]))
            let card = data.cards.count
            data.cards.append(.init(
                id: CardID(Int64(card)), note: card, deck: deck, isStarted: isStarted, isSuspended: isSuspended,
                isDue: isDue, interval: 30, lapses: lapses, recall: recall
            ))
            for index in 0..<(right + wrong) {
                data.reviews.append(.init(card: card, daysAgo: daysAgo, isCorrect: index < right, seconds: 6))
            }
            return card
        }

        func report(_ period: StatsPeriod = .all, track: MedicalTrack? = nil) -> StudyReport {
            StudyReport(StudyDigest(data), track: track, period: period)
        }
    }

    private let renal = "#AK_Step1_v12::^Systems::Renal", cardio = "#AK_Step1_v12::^Systems::Cardio"
    private func topic(_ name: String) -> String { "#AK_Step1_v12::#FirstAid::07_Cardiovascular::04_Path::01_\(name)" }

    @Test func aCardCountsInEverySystemItServesButOnceInAll() {
        var notes = Notes()
        notes.add([renal, cardio], right: 3, wrong: 1, recall: 0.5)
        notes.add([renal], isStarted: false)
        let report = notes.report()
        #expect(report.all.tally.cards == 2)
        #expect(report.all.tally.tests == 4)
        #expect(report.systems[.renal]?.tally.cards == 2)
        #expect(report.systems[.renal]?.tally.mastery == 0.25)
        #expect(report.systems[.renal]?.tally.recall == 0.5)
        #expect(report.systems[.cardiovascular]?.tally.retention == 0.75)
        #expect(report.systems[.cardiovascular]?.tally.secondsPerAnswer == 6)
    }

    @Test func onlyAnswersThatTestTheMemoryCount() {
        var notes = Notes()
        notes.add([renal], right: 1)
        notes.data.reviews.append(.init(card: 0, daysAgo: 0, isCorrect: false, isTest: false))
        let tally = notes.report().all.tally
        #expect(tally.answers == 2)
        #expect(tally.retention == 1)
    }

    @Test func thePeriodIsComparedWithTheOneBefore() throws {
        var notes = Notes()
        notes.add([renal], right: 18, wrong: 2, daysAgo: 6)
        notes.add([renal], right: 10, wrong: 10, daysAgo: 7)
        notes.add([renal], right: 0, wrong: 50, daysAgo: 14)
        let tally = notes.report(.week).all.tally
        #expect(tally.tests == 20)
        #expect(abs(try #require(tally.change) - 0.4) < 0.001)
        #expect(notes.report().all.tally.change == nil)
    }

    @Test func theWeakestSystemsHaveEnoughAnswers() {
        var notes = Notes()
        notes.add([renal], right: 12, wrong: 8)
        notes.add([cardio], right: 0, wrong: 19)
        notes.add(["#AK_Step1_v12::^Systems::Neuro"], right: 10, wrong: 10)
        notes.add(["#AK_Step1_v12::^Systems::GI"], right: 19, wrong: 1)
        #expect(notes.report().weakestSystems.map(\.system) == [.neurology, .renal])
    }

    @Test func aFewBadAnswersDoNotOutrankMany() {
        var notes = Notes()
        notes.add([topic("Endocarditis")], right: 2, wrong: 6)
        notes.add([topic("Murmurs")], right: 30, wrong: 70)
        notes.add([topic("Shock")], right: 90, wrong: 10)
        notes.add([topic("Aneurysm")], wrong: 7)
        let topics = notes.report().weakestTopics(limit: 5)
        #expect(topics.map(\.name) == ["Murmurs", "Endocarditis"])
        #expect(topics.first?.systems == [.cardiovascular])
    }

    @Test func twoNamesForTheSameCardsAreListedOnce() {
        var notes = Notes()
        for _ in 0..<3 { notes.add([topic("Murmurs"), topic("Valve_disease")], wrong: 5) }
        let report = notes.report()
        #expect(report.topics.count == 2)
        #expect(report.weakestTopics(limit: 5).count == 1)
    }

    @Test func highYieldCardsNeverSeenAreFound() {
        let highYield = "#AK_Step1_v12::#Low/HighYield::1-HighYield"
        var notes = Notes()
        notes.add([topic("Shock"), highYield], isStarted: false)
        notes.add([topic("Murmurs"), highYield], isStarted: false)
        notes.add([topic("Murmurs"), highYield], isStarted: false)
        notes.add([topic("Aneurysm"), "#AK_Step1_v12::#Low/HighYield::5-LowYield"], isStarted: false)
        notes.add([topic("Tetralogy"), highYield], recall: 0.9)
        #expect(notes.report().unseenHighYield(for: .step1, limit: 5).map(\.name) == ["Murmurs", "Shock"])
    }

    /// AnKing calls 1 and 2 high yield; 3 is only for a while, 4 and 5 are low.
    @Test(arguments: [
        ("1-HighYield", 1), ("2-RelativelyHighYield", 1), ("3-HighYield-temporary", 0), ("4-LowerYield", 0), ("5-LowYield", 0),
    ])
    func highYieldIsWhatAnKingCallsHighYield(level: String, count: Int) {
        var notes = Notes()
        notes.add([topic("Shock"), "#AK_Step1_v12::#Low/HighYield::\(level)"], isStarted: false)
        #expect(notes.report().all.tally.step1.cards == count)
        #expect(notes.report().all.tally.step2.cards == 0)
    }

    @Test(arguments: [
        ("#AK_Step2_v12::#NBME::Form11::Section_2", StepExam.step2), ("#AK_Step2_v11::#CMS::Surgery::Form_06", .step2),
        ("#AK_Step3_v12::#NBME::Form7", .step3), ("#AK_Step3_v12::#UWorld::CCS::Case4", .step3),
        ("#AK_Step1_v12::#NBME::30", nil), ("#AK_Step2_v12::#UWorld::Step::1234", nil), ("#AK_Step3_v12::#UWorld::5854", nil),
    ])
    func theLaterStepsTakeTheCardsOfTheirPracticeExams(tag: String, exam: StepExam?) {
        var notes = Notes()
        notes.add([topic("Shock"), tag], isStarted: false)
        let report = notes.report()
        for other in StepExam.allCases {
            #expect(report.all.tally.highYield(for: other).cards == (other == exam ? 1 : 0))
            #expect(report.unseenHighYield(for: other, limit: 5).count == (other == exam ? 1 : 0))
        }
    }

    @Test func anEmptyHighYieldListSaysWhy() {
        var notes = Notes()
        notes.add([topic("Shock"), "#AK_Step1_v12::#Low/HighYield::1-HighYield"])
        notes.add([renal, "#AK_Step2_v12::#NBME::Form11"], isStarted: false)
        let report = notes.report()
        func caption(_ exam: StepExam, _ place: MedicalSystem?) -> String {
            report.highYieldCaption(for: exam, in: place, isEmpty: true)
        }
        // Started, none in this system, and none in the whole deck.
        #expect(caption(.step1, .cardiovascular) == caption(.step1, nil))
        #expect(caption(.step1, .renal) != caption(.step1, .cardiovascular))
        #expect(caption(.step1, .renal) == caption(.step2, .cardiovascular))
        #expect(caption(.step3, .cardiovascular) == caption(.step3, nil))
        #expect(caption(.step3, .cardiovascular) != caption(.step2, .cardiovascular))
        #expect(caption(.step1, .cardiovascular) != report.highYieldCaption(for: .step1, in: .cardiovascular, isEmpty: false))
    }

    @Test func anOldCopyOfTheDeckTellsHowMuchIsRated() {
        var notes = Notes()
        notes.add(["#AK_Step1_v11::^Other::^HighYield::1-HighYield"], isStarted: false)
        notes.add(["#AK_Step1_v11::#Low/HighYield::5-LowYield"], isStarted: false)
        notes.add([renal.replacingOccurrences(of: "v12", with: "v11")], isStarted: false)
        notes.add(["verb"], deck: 1)
        let report = notes.report()
        #expect(report.digest.ratedNotes == 2)
        #expect(report.digest.step1Notes == 3)
        #expect(report.all.tally.step1.cards == 1)
    }

    @Test func whatIsNoMedicineIsCountedByDeck() {
        var notes = Notes()
        notes.add(["verb"], deck: 1, right: 2, wrong: 18)
        let report = notes.report()
        #expect(report.weakestTopics(limit: 5).map(\.name) == ["Verbs"])
        #expect(report.topics.first?.systems == [])
        #expect(report.weakestSystems.isEmpty)
        #expect(notes.report(track: .usmle).all.cards.isEmpty)
    }

    @Test func theCardsThatHelpMostComeFirst() {
        let highYield = "#AK_Step1_v12::#Low/HighYield::1-HighYield"
        var notes = Notes()
        let known = notes.add([renal], recall: 0.97)
        let new = notes.add([renal], isStarted: false)
        let newHighYield = notes.add([renal, highYield], isStarted: false)
        let fading = notes.add([renal], recall: 0.2, isSuspended: true, lapses: 4)
        let fadingHighYield = notes.add([renal, highYield], recall: 0.6)
        let report = notes.report()
        #expect(report.cardsToStudy(report.all.cards, for: .step1).map { Int($0.id.rawValue) }
            == [fadingHighYield, fading, newHighYield, new, known])
        #expect(report.cardsToStudy(report.all.cards, for: .step1, limit: 2).count == 2)
        #expect(report.fading(name: "").cards == [fading, fadingHighYield])
        #expect(report.fading(name: "").tally.paused == 1)
        #expect(report.hard(name: "").cards == [fading])
        #expect(report.search(of: [new, known]) == "nid:100,101")
    }

    @Test func aSessionHasOneCardOfEachNote() {
        var notes = Notes()
        let best = notes.add([renal], recall: 0.2)
        let other = notes.add([renal], recall: 0.5)
        notes.data.cards.append(.init(
            id: CardID(9), note: best, deck: 0, isStarted: true, isSuspended: false, interval: 1, lapses: 0, recall: 0.3
        ))
        let report = notes.report()
        #expect(report.cardsToStudy(report.all.cards, for: .step1).map { Int($0.id.rawValue) } == [best, other])
    }

    @Test func aGroupIsFoundAgainAfterTheCollectionChanged() {
        var notes = Notes()
        notes.add([cardio], recall: 0.9)
        notes.add([renal], recall: 0.2)
        let old = notes.report()
        // The first card is deleted, the other one was studied.
        let studied = notes.data.cards[1]
        notes.data.cards = [.init(
            id: studied.id, note: 1, deck: 0, isStarted: true, isSuspended: false, interval: 1, lapses: 0, recall: 0.8
        )]
        let new = notes.report().recounted(old.fading(name: "Fading"), from: old)
        #expect(new.name == "Fading")
        #expect(new.cards == [0])
        #expect(new.tally.recall == 0.8)
    }

    @Test func missedQuestionsStayUntilTheirCardsAreKnown() {
        func question(_ id: Int) -> String { "#AK_Step1_v12::#UWorld::Step::\(id)" }
        var notes = Notes()
        notes.add([renal, question(1)], recall: 0.3)
        notes.add([renal, question(2)], recall: 0.95)
        notes.add([cardio, question(3)], isStarted: false)
        notes.add([renal, question(4), "#AK_Step1_v12::#UWorld::COMLEX::5"], recall: 0.3)
        var log = QuestionLog()
        for (id, isCorrect) in [(1, false), (2, false), (3, false), (4, true), (99, false)] {
            log.record(.init(isCorrect: isCorrect, date: .now, system: .surgery), bank: .uworld, question: "\(id)")
        }
        let report = notes.report()
        #expect(report.questions.count == 4)
        #expect(report.missed(in: log).map(\.question.id) == ["3", "1"])
        #expect(report.banks[.uworld]?.tally.cards == 4)
        #expect(report.banks(in: .cardiovascular)[.uworld]?.tally.cards == 1)
        // The cards know the system better than what was saved with the answer.
        let systems = Dictionary(uniqueKeysWithValues: log.solved.map { ($0.question, report.systems(of: $0)) })
        #expect(systems["1"] == [.renal])
        #expect(systems["99"] == [.surgery])
    }

    @Test func theHistoryLeavesOutStepsWithHardlyAnAnswer() {
        var notes = Notes()
        notes.add([renal], right: 5, wrong: 5, daysAgo: 100)
        notes.add([renal], right: 1, daysAgo: 50)
        notes.add([renal], right: 9, wrong: 1, daysAgo: 0)
        let report = notes.report()
        #expect(report.history(of: report.all.cards).map(\.retention) == [0.5, 0.9])
        #expect(report.history(of: [2]).isEmpty)
    }

    // MARK: - Today

    private let rated = "#AK_Step1_v12::^HighYield::1-HighYield"
    private func question(_ id: Int) -> String { "#AK_Step1_v12::#UWorld::Step::\(id)" }

    private func plan(
        _ notes: Notes, log: QuestionLog = QuestionLog(), minutes: Int = 10, pace: StudyPace = StudyPace(),
        canWait: Bool = true, decksOff: Set<String> = []
    ) -> TodayPlan {
        TodayPlan(
            notes.report(), log: log, exam: .step1, minutes: minutes, pace: pace, canWait: canWait, decksOff: decksOff
        )
    }

    @Test func theSessionTakesForgottenAndMissedCardsInTurnAndNewOnesLast() {
        var notes = Notes()
        let due = notes.add([], recall: 0.8, isDue: true)
        let forgotten = notes.add([], recall: 0.3, isSuspended: true)
        notes.add([], recall: 0.9, isSuspended: true)
        let guessed = notes.add([question(1)], isStarted: false)
        let sure = notes.add([question(2)], recall: 0.2, isSuspended: true)
        let new = notes.add([rated, topic("Murmurs")], isStarted: false)
        notes.add([topic("Murmurs")], isStarted: false)
        var log = QuestionLog()
        log.record(.init(isCorrect: false, date: .now, system: nil, wasSure: false), bank: .uworld, question: "1")
        log.record(.init(isCorrect: false, date: .now, system: nil, wasSure: true), bank: .uworld, question: "2")

        let plan = plan(notes, log: log)
        #expect(plan.cards.map(\.id.rawValue) == [due, forgotten, sure, guessed, new].map(Int64.init))
        #expect(plan.counts == [.due: 1, .forgotten: 1, .missed: 2, .new: 1])
        #expect(plan.minutesDone == 0 && plan.waiting == 0 && plan.forgottenLeft == 0)
    }

    @Test func theSessionLeavesOutTheDecksThatAreOff() {
        var notes = Notes()
        let due = notes.add([], recall: 0.8, isDue: true)
        let new = notes.add([rated, topic("Murmurs")], isStarted: false)
        // One of each kind in the other deck, whose topics have more cards.
        notes.add([], deck: 1, wrong: 1, recall: 0.5, isDue: true)
        notes.add([], deck: 1, recall: 0.8, isDue: true)
        notes.add([], deck: 1, recall: 0.99, isDue: true)
        notes.add([], deck: 1, recall: 0.3, isSuspended: true)
        notes.add([question(1)], deck: 1, isStarted: false)
        for number in 0..<6 {
            for _ in 0..<2 { notes.add([rated, topic("Other \(number)")], deck: 1, isStarted: false) }
        }
        var log = QuestionLog()
        log.record(.init(isCorrect: false, date: .now, system: nil), bank: .uworld, question: "1")

        #expect(plan(notes, log: log, minutes: 60).cards.count > 2)
        let plan = plan(notes, log: log, minutes: 60, decksOff: ["Spanish::Verbs"])
        #expect(plan.cards.map(\.id.rawValue) == [due, new].map(Int64.init))
        #expect(plan.waiting == 0 && plan.forgottenLeft == 0)
    }

    @Test func theSessionFitsIntoTheTimeThatIsLeft() {
        var notes = Notes()
        for _ in 0..<40 { notes.add([], recall: 0.3) }
        for number in 0..<40 { notes.add([rated, topic("Topic \(number)")], isStarted: false) }
        func pace(_ secondsToday: Double) -> StudyPace {
            StudyPace(perCard: .init(new: 60, learning: 10, review: 6), secondsToday: secondsToday)
        }
        #expect(plan(notes, minutes: 3, pace: pace(0)).counts == [.forgotten: 30])
        // Forty cards of 6 seconds, then the new ones, which take a minute each.
        #expect(plan(notes, minutes: 7, pace: pace(0)).counts == [.forgotten: 40, .new: 3])
        // Two of the three minutes, on a card that is not asked again today.
        let today = notes.add([], right: 1, recall: 0.1)
        let left = plan(notes, minutes: 3, pace: pace(120))
        #expect(left.minutesDone == 2 && left.cards.count == 10)
        #expect(!left.cards.contains { $0.id.rawValue == Int64(today) })
        #expect(plan(notes, minutes: 2, pace: pace(120)).cards.isEmpty)
        #expect(plan(notes, minutes: 2, pace: pace(500)).cards.isEmpty)
        // Cards still being learned take their own ten seconds.
        var learning = Notes()
        for _ in 0..<20 { learning.add([], wrong: 1, daysAgo: 1, isDue: true) }
        #expect(plan(learning, minutes: 1, pace: pace(0)).cards.count == 6)
    }

    @Test func theSessionKeepsToTheOptionsOfEachDeck() {
        var notes = Notes()
        notes.data.options = [0: .init(newLimit: 2, reviewLimit: 4, desiredRetention: 0.97), 1: .init(newLimit: 0)]
        // One review and one new card were done today, the new one in two steps.
        notes.add([], right: 1, daysAgo: 9)
        notes.data.reviews.append(.init(card: 0, daysAgo: 0, isCorrect: true))
        notes.add([], right: 2)
        for _ in 0..<9 { notes.add([], recall: 0.5, isDue: true) }
        for deck in [0, 0, 1] { notes.add([rated, topic("Topic \(notes.data.cards.count)")], deck: deck, isStarted: false) }
        // What the user asked for by name comes anyway.
        notes.add([question(1)], recall: 0.2, isSuspended: true)
        notes.add([question(2)], deck: 1, isStarted: false)
        var log = QuestionLog()
        for id in ["1", "2"] {
            log.record(.init(isCorrect: false, date: .now, system: nil), bank: .uworld, question: id)
        }
        #expect(plan(notes, log: log, minutes: 60).counts == [.due: 2, .missed: 2, .new: 1])

        // Sure enough for most decks, but this one wants to be surer.
        var sure = Notes()
        sure.data.options = notes.data.options
        for deck in [1, 0, 1] { sure.add([], deck: deck, recall: 0.96, isDue: true) }
        #expect(plan(sure).cards.map(\.id.rawValue) == [0, 1])
        #expect(plan(sure).waiting == 1)
    }

    @Test func manyDueCardsDoNotKeepSuspendedOnesAway() {
        var notes = Notes()
        for _ in 0..<100 { notes.add([], recall: 0.5, isDue: true) }
        for _ in 0..<100 { notes.add([], recall: 0.4, isSuspended: true) }
        // 25 seconds a card, as nobody knows better yet.
        let plan = plan(notes, minutes: 10)
        #expect(plan.counts == [.due: 12, .forgotten: 12])
        #expect(plan.forgottenLeft == 88)
    }

    @Test func cardsStillBeingLearnedComeBackFirstWhenASessionWasLeftEarly() {
        var notes = Notes()
        notes.add([], recall: 0.2, isDue: true)
        let failed = notes.add([], wrong: 1, recall: 0.9, isDue: true)
        // Right, but with a step left today.
        let learned = notes.add([], right: 1, isDue: true)
        // Done for today, one of them without a step after a wrong answer.
        notes.add([], right: 1, recall: 0.4)
        notes.add([], wrong: 1, recall: 0.4)
        notes.add([], wrong: 1, recall: 0.4, isSuspended: true, isDue: true)
        let earlier = notes.add([], wrong: 1, daysAgo: 3, recall: 0.8, isDue: true)
        #expect(plan(notes).cards.map(\.id.rawValue) == [failed, learned, earlier, 0].map(Int64.init))
    }

    @Test func surelyKnownCardsWaitButOneInTenIsChecked() {
        var notes = Notes()
        for _ in 0..<40 { notes.add([], recall: 0.97, isDue: true) }
        notes.add([], recall: 0.94, isDue: true)
        let waiting = plan(notes, minutes: 60)
        #expect(waiting.waiting == 36)
        #expect(waiting.counts == [.due: 5])
        let all = plan(notes, minutes: 60, canWait: false)
        #expect(all.waiting == 0 && all.counts == [.due: 41])
    }
}
