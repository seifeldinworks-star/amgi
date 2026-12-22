//
//  StudyReminderTests.swift
//  AppSharedTests
//

@testable import AppShared
import Foundation
import Testing

@MainActor
@Suite("Study reminder")
struct StudyReminderTests {
    private let calendar = Calendar.current

    /// 10 in the morning.
    private func morning() throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: 2, hour: 10)))
    }

    private func reminders(at minute: Int, _ day: StudyReminder.Day) throws -> [StudyReminder.Reminder] {
        StudyReminder.reminders(at: minute, for: day, now: try morning(), calendar: calendar)
    }

    @Test func comesOnceADayForTwoWeeks() throws {
        let planned = try reminders(at: 20 * 60, .init(due: 30, minutes: 5, goal: 50))
        #expect(planned.count == 14)
        #expect(Set(planned.map(\.identifier)).count == 14)
        #expect(planned.first?.text.contains("30") == true)
        #expect(planned.allSatisfy { calendar.component(.hour, from: $0.date) == 20 })
    }

    @Test func staysQuietTodayWhenTheGoalIsReachedOrNothingIsDue() throws {
        #expect(try reminders(at: 20 * 60, .init(due: 30, answered: 50, goal: 50)).count == 13)
        #expect(try reminders(at: 20 * 60, .init(due: 0, goal: 50)).count == 13)
        // The time has passed already.
        #expect(try reminders(at: 9 * 60, .init(due: 30, goal: 50)).count == 13)
    }

    @Test func speaksOfTheStreakOnlyWhileItIsAtStake() throws {
        let planned = try reminders(at: 20 * 60, .init(due: 30, goal: 50, streak: 12))
        #expect(planned.first?.text.contains("12") == true)
        #expect(planned.dropFirst().allSatisfy { !$0.text.contains("12") })
    }
}
