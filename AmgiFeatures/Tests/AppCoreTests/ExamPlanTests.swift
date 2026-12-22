//
//  ExamPlanTests.swift
//  AppCoreTests
//

import AnkiKit
@testable import AppCore
import Foundation
import Testing

@Suite("Exam plan")
struct ExamPlanTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func pace(days: Int, reviewDays: Int = 7, newCards: Int, startedToday: Int = 0) -> ExamPace {
        let date = Calendar.current.date(byAdding: .day, value: days, to: today) ?? today
        return ExamPace(
            ExamPlan(name: "Step 1", date: date, deckID: DeckID(1), reviewDays: reviewDays),
            newCards: newCards, startedToday: startedToday, today: today
        )
    }

    @Test func spreadsTheNewCardsOverTheDaysBeforeTheReviewDays() {
        let read = pace(days: 90, newCards: 3400)
        #expect(read.daysLeft == 90)
        #expect(read.learningDays == 83)
        // 3400 / 83 is 40.96, and 40 a day would not be enough.
        #expect(read.perDay == 41)
        #expect(read.days(at: 20) == 170)
        #expect(read.days(at: 0) == nil)
    }

    @Test func noDayLeftMeansNoPace() {
        #expect(pace(days: 5, newCards: 100).perDay == nil)
        #expect(pace(days: 5, reviewDays: 0, newCards: 100).perDay == 20)
        #expect(pace(days: -3, newCards: 100).daysLeft == -3)
        #expect(pace(days: 30, newCards: 0).perDay == 0)
    }

    @Test func studyingTodayDoesNotLowerTheDailyNumber() {
        #expect(pace(days: 10, reviewDays: 0, newCards: 100).perDay == 10)
        #expect(pace(days: 10, reviewDays: 0, newCards: 90, startedToday: 10).perDay == 10)
        // The next morning.
        #expect(pace(days: 9, reviewDays: 0, newCards: 90).perDay == 10)
    }

    @Test func ankisDayEndsInTheNight() throws {
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour)))
        }
        let plan = ExamPlan(name: "Step 1", date: try at(22, 23), deckID: DeckID(1))
        #expect(ExamPace(plan, newCards: 1, today: try at(20, 23)).daysLeft == 2)
        #expect(ExamPace(plan, newCards: 1, today: try at(21, 1)).daysLeft == 2)
        #expect(ExamPace(plan, newCards: 1, today: try at(21, 5)).daysLeft == 1)
    }

    @Test func theExamIsADayAndNotAMoment() throws {
        let evening = try #require(Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 22, hour: 22)))
        let plan = ExamPlan(name: "Step 1", date: evening, deckID: DeckID(1))
        #expect(plan.date == Calendar.current.startOfDay(for: evening))
        let saved = try #require(String(data: JSONEncoder().encode(plan), encoding: .utf8))
        #expect(saved.contains("\"day\":22"))
    }

    @Test func eachProfileKeepsItsOwnPlan() throws {
        let name = "exam-plan-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let plan = ExamPlan(name: "Step 1", date: today, deckID: DeckID(7), reviewDays: 14)

        ExamPlan.save(plan, profileID: "a", to: defaults)
        #expect(ExamPlan.load(profileID: "a", from: defaults) == plan)
        #expect(ExamPlan.load(profileID: "b", from: defaults) == nil)
        ExamPlan.save(nil, profileID: "a", to: defaults)
        #expect(ExamPlan.load(profileID: "a", from: defaults) == nil)
    }
}
