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

    private func pace(days: Int, reviewDays: Int = 7, newCards: Int) -> ExamPace {
        let date = Calendar.current.date(byAdding: .day, value: days, to: today) ?? today
        return ExamPace(
            ExamPlan(name: "Step 1", date: date, deckID: DeckID(1), reviewDays: reviewDays),
            newCards: newCards, today: today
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
