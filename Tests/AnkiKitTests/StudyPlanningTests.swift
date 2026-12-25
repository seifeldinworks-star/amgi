//
//  StudyPlanningTests.swift
//  AnkiKitTests
//

import Testing
@testable import AnkiKit

@Suite("Time a study day takes")
struct StudyPaceTests {
    private let pace = StudyPace(perCard: .init(new: 40, learning: 20, review: 10))

    @Test func everyKindOfCardTakesItsOwnTime() {
        #expect(pace.minutes(for: DeckCounts(newCount: 3, learnCount: 6, reviewCount: 48)) == 12)
    }

    @Test func anyCardTakesAMinuteAndNoCardTakesNone() {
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
