//
//  StudyPlanningTests.swift
//  AnkiKitTests
//

import Testing
@testable import AnkiKit

@Suite("Weekly streak freeze")
struct StreakFreezeTests {
    private func streak(_ studied: [Int], window: Int = 60) -> DayStreak {
        DayStreak(totals: Dictionary(uniqueKeysWithValues: studied.map { ($0, 1) }), window: window, freezes: true)
    }

    @Test func oneMissedDayIsForgivenButNotCounted() {
        let read = streak([0, -1, -3, -4])
        #expect(read.days == 4)
        #expect(read.frozen == [-2])
    }

    @Test func twoMissedDaysInARowBreakIt() {
        #expect(streak([0, -1, -4, -5]).days == 2)
        #expect(streak([0, -1, -4, -5]).frozen.isEmpty)
    }

    @Test func theNextFreezeIsReadyAWeekLater() {
        // Missed -2 and -5: too close. Missed -2 and -9: a week apart.
        #expect(streak([0, -1, -3, -4, -6, -7]).days == 4)
        let read = streak([0, -1] + Array(-8 ... -3) + [-10, -11])
        #expect(read.days == 10)
        #expect(read.frozen == [-2, -9])
    }

    @Test func aTodayWithoutStudyingYetUsesNoFreeze() {
        let read = streak([-1, -2])
        #expect(read.days == 2)
        #expect(read.frozen.isEmpty)
    }

    @Test func theDayBeforeTheFirstReviewIsNoFreeze() {
        #expect(streak([0]).frozen.isEmpty)
        #expect(streak([]).days == 0)
    }
}

@Suite("Time a study day takes")
struct StudyPaceTests {
    @Test func usesTheUsersOwnAnswerTimes() throws {
        let pace = try #require(StudyPace(ReviewCountsAndTimes(
            count: [0: .init(learn: 20, relearn: 10, young: 40)],
            time: [0: .init(learn: 200_000, relearn: 100_000, young: 400_000)]
        )))
        #expect(pace.learning == 10)
        #expect(pace.new == 20)
        // 10 s, and a quarter of the cards is asked again for 10 s.
        #expect(pace.review == 12.5)
        #expect(pace.minutes(for: DeckCounts(newCount: 3, learnCount: 0, reviewCount: 48)) == 11)
    }

    @Test func saysNothingWithoutEnoughAnswers() {
        #expect(StudyPace(ReviewCountsAndTimes()) == nil)
        #expect(StudyPace(ReviewCountsAndTimes(
            count: [0: .init(young: 19)], time: [0: .init(young: 100_000)]
        )) == nil)
        // Long ago does not count.
        #expect(StudyPace(ReviewCountsAndTimes(
            count: [-200: .init(young: 500)], time: [-200: .init(young: 5_000_000)]
        )) == nil)
    }

    @Test func anyCardTakesAMinuteAndNoCardTakesNone() throws {
        let pace = try #require(StudyPace(ReviewCountsAndTimes(
            count: [0: .init(young: 100)], time: [0: .init(young: 100_000)]
        )))
        #expect(pace.minutes(for: DeckCounts(newCount: 0, learnCount: 0, reviewCount: 1)) == 1)
        #expect(pace.minutes(for: .zero) == 0)
    }
}

@Suite("Custom study")
struct CustomStudyTests {
    @Test func eachKindHasItsSearch() {
        #expect(CustomStudy.forgotten(days: 2).search(in: nil) == "rated:2:1")
        #expect(CustomStudy.ahead(days: 3).search(in: nil) == "prop:due>0 prop:due<=3")
        #expect(CustomStudy.preview(days: 7).search(in: nil) == "is:new added:7")
        #expect(CustomStudy.cram.search(in: "Heart") == "-is:new \(DeckSearch.term("Heart"))")
    }

    @Test func practiceLeavesTheScheduleAlone() {
        let practice: [CustomStudy] = [.forgotten(days: 1), .preview(days: 1), .cram, .tag("a", .all)]
        let real: [CustomStudy] = [.ahead(days: 1), .leeches, .tag("a", .due), .tag("a", .new)]
        #expect(practice.allSatisfy { !$0.reschedules })
        #expect(real.allSatisfy { $0.reschedules })
    }
}
