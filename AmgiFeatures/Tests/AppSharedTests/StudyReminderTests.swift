//
//  StudyReminderTests.swift
//  AppSharedTests
//

import AnkiClients
import AnkiKit
import AppCore
@testable import AppShared
import ConcurrencyExtras
import Dependencies
import Foundation
import Sharing
import Testing
import Theme
import UserNotifications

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

    @Test func staysQuietAboutDecksThatAreOff() async {
        let profile = UUID().uuidString, texts = LockIsolated<[String: String]>([:])
        let tree = [("Heart", 3), ("German", 90)].enumerated().map { index, deck in
            DeckTreeNode(
                id: DeckID(Int64(index)), name: deck.0, fullName: deck.0,
                counts: .init(newCount: 0, learnCount: 0, reviewCount: deck.1)
            )
        }
        var today = TodayDecks()
        today.turn(DeckID(1), on: false, in: tree)
        today.save(profileID: profile)
        defer { TodayDecks().save(profileID: profile) }
        await withDependencies {
            $0.defaultAppStorage = .inMemory
            $0.statsClient.fetchGraphs = { _, _ in GraphsSnapshot() }
            $0.statsClient.studyPace = { StudyPace() }
            $0.deckClient.fetchTree = { tree }
            $0.wordSpotlightNotificationClient.authorizationStatus = { .authorized }
            $0.wordSpotlightNotificationClient.removePendingRequests = { _ in }
            $0.wordSpotlightNotificationClient.addRequest = { request in
                let (identifier, text) = (request.identifier, request.content.body)
                texts.withValue { $0[identifier] = text }
            }
        } operation: {
            @Shared(.studyReminder) var isOn
            @Shared(.studyReminderMinute) var minute
            $isOn.withLock { $0 = true }
            $minute.withLock { $0 = 23 * 60 + 59 }
            let store = CollectionStore(profileID: { profile })
            await withDependencies { $0.collectionStore = store } operation: { await StudyReminder().refresh() }
            #expect(texts.value["study-reminder.0"]?.contains("3") == true)
            #expect(texts.value["study-reminder.0"]?.contains("93") == false)
        }
    }

    @Test func reachingTheGoalTakesTodaysReminderAway() async {
        let answered = LockIsolated(0), pending = LockIsolated<Set<String>>([])
        await withDependencies {
            $0.defaultAppStorage = .inMemory
            $0.statsClient.fetchGraphs = { _, _ in
                GraphsSnapshot(reviews: .init(count: [0: .init(learn: answered.value)]))
            }
            $0.statsClient.studyPace = { StudyPace() }
            $0.deckClient.fetchTree = { [DeckTreeNode(id: DeckID(1), name: "Heart", fullName: "Heart", counts: .init(newCount: 0, learnCount: 0, reviewCount: 9))] }
            $0.wordSpotlightNotificationClient.authorizationStatus = { .authorized }
            $0.wordSpotlightNotificationClient.removePendingRequests = { ids in pending.withValue { $0.subtract(ids) } }
            $0.wordSpotlightNotificationClient.addRequest = { request in
                let identifier = request.identifier
                pending.withValue { _ = $0.insert(identifier) }
            }
        } operation: {
            @Shared(.studyReminder) var isOn
            @Shared(.studyReminderMinute) var minute
            @Shared(.dailyGoal) var goal
            $isOn.withLock { $0 = true }
            // Late, so that today's time is still ahead.
            $minute.withLock { $0 = 23 * 60 + 59 }
            $goal.withLock { $0 = 10 }
            @Dependency(\.collectionStore) var store
            let reminder = StudyReminder()
            await reminder.refresh()
            #expect(pending.value.contains("study-reminder.0"))

            answered.setValue(10)
            store.invalidateAll()
            await reminder.refresh()
            #expect(!pending.value.contains("study-reminder.0"))
            #expect(pending.value.contains("study-reminder.1"))
        }
    }
}
