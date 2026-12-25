//
//  StudyReminder.swift
//  AppShared
//

import AnkiKit
import AppCore
import Dependencies
import Foundation
import Observation
import Sharing
import Theme
import UserNotifications

/// The daily "time to study" notification. It is written anew whenever the
/// collection changes, so a day whose goal is reached stays quiet, and it stops
/// after two weeks in which the app was never opened.
@MainActor
@Observable
package final class StudyReminder {
    package static let shared = StudyReminder()

    /// Whether iOS keeps the reminder from appearing.
    package private(set) var isBlocked = false

    static let identifiers = (0..<14).map { "study-reminder.\($0)" }

    /// What the texts say.
    struct Day: Equatable {
        var due = 0
        var minutes: Int?
        var answered = 0
        var goal = 1
        var streak = 0
        var rolloverHour = 4
    }

    struct Reminder: Equatable {
        let identifier: String
        let date: Date
        let text: String
    }

    @ObservationIgnored @Dependency(\.wordSpotlightNotificationClient) private var client
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored @Shared(.studyReminder) private var isOn
    @ObservationIgnored @Shared(.studyReminderMinute) private var minute
    @ObservationIgnored @Shared(.dailyGoal) private var goal
    @ObservationIgnored private var update: Task<Void, Never>?

    package init() {}

    /// Asks iOS for permission. False leaves the reminder off.
    package func turnOn() async -> Bool {
        let isAllowed = (try? await client.requestPermission()) ?? false
        isBlocked = !isAllowed
        $isOn.withLock { $0 = isAllowed }
        await refresh()
        return isAllowed
    }

    /// One at a time, so that a newer plan is never overwritten by an older one.
    package func refresh() async {
        let previous = update
        previous?.cancel()
        let task = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await schedule()
        }
        update = task
        await task.value
    }

    private func schedule() async {
        guard isOn else { return client.removeRequests(Self.identifiers) }
        let status = await client.authorizationStatus()
        isBlocked = status == .denied
        guard status == .authorized || status == .provisional else { return client.removeRequests(Self.identifiers) }
        let reminders = Self.reminders(at: minute, for: await today())
        guard !Task.isCancelled else { return }
        let planned = Set(reminders.map(\.identifier))
        client.removePendingRequests(Self.identifiers.filter { !planned.contains($0) })
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = L("Time to study")
            content.body = reminder.text
            let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            // One that cannot be added is simply missing; the others still come.
            try? await client.addRequest(UNNotificationRequest(
                identifier: reminder.identifier, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false)
            ))
        }
    }

    private func today() async -> Day {
        guard let graphs = try? await store.reviewYear(), let tree = try? await store.tree() else { return Day(due: 1) }
        let counts = store.todayDecks.counts(in: tree)
        return Day(
            due: counts.total,
            minutes: await store.pace()?.minutes(for: counts),
            answered: graphs.reviews.count[0]?.total ?? 0,
            goal: goal,
            streak: (try? await store.streak(in: graphs.reviews.count))?.days ?? 0,
            rolloverHour: graphs.rolloverHour
        )
    }

    static func reminders(
        at minute: Int, for day: Day, now: Date = .now, calendar: Calendar = .current
    ) -> [Reminder] {
        let today = AnkiDay.start(of: now, rolloverHour: day.rolloverHour, calendar: calendar)
        return identifiers.enumerated().compactMap { index, identifier in
            guard let morning = calendar.date(byAdding: .day, value: index, to: calendar.startOfDay(for: now)),
                  let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: morning),
                  date > now else { return nil }
            // Anki's day ends in the night, so 1 am still belongs to yesterday.
            let start = AnkiDay.start(of: date, rolloverHour: day.rolloverHour, calendar: calendar)
            let ahead = calendar.dateComponents([.day], from: today, to: start).day ?? 0
            guard let text = text(ahead: ahead, day) else { return nil }
            return Reminder(identifier: identifier, date: date, text: text)
        }
    }

    /// Nil when there is nothing to remind of. Nobody knows today whether the
    /// streak still stands the day after tomorrow.
    private static func text(ahead: Int, _ day: Day) -> String? {
        switch ahead {
        case 0 where day.due == 0 || day.answered >= day.goal: nil
        case 0 where day.answered == 0 && day.streak > 1: L("Study today to keep your streak of \(day.streak) days.")
        case 0:
            if let minutes = day.minutes { L("\(day.due) cards are waiting, about \(minutes) min.") }
            else { L("\(day.due) cards are waiting.") }
        case 1 where day.answered > 0 && day.streak > 1: L("Study today to keep your streak of \(day.streak) days.")
        default: L("A few cards a day keep what you learned.")
        }
    }
}
