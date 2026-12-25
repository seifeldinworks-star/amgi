//
//  StudyDaysAWeekTests.swift
//  AppCoreTests
//

import AnkiKit
import AppCore
import Foundation
import Testing

@Test("Each deck of each profile keeps its study days a week")
func studyDaysAWeekAreKept() throws {
    let suite = "study-days-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let heart = DeckID(1), lungs = DeckID(2)
    StudyDaysAWeek.save(5, for: heart, profileID: "a", to: defaults)
    StudyDaysAWeek.save(3, for: lungs, profileID: "a", to: defaults)
    StudyDaysAWeek.save(4, for: heart, profileID: "a", to: defaults)
    #expect(StudyDaysAWeek.load(heart, profileID: "a", from: defaults) == 4)
    #expect(StudyDaysAWeek.load(lungs, profileID: "a", from: defaults) == 3)
    #expect(StudyDaysAWeek.load(heart, profileID: "b", from: defaults) == nil)
}
