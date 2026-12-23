//
//  ImproveVisualsTests.swift
//  StatsFeatureTests
//

import AnkiKit
import AppShared
@testable import StatsFeature
import SwiftUI
import Testing
import Theme
import UI

@MainActor
struct ImproveVisualsTests {
    @Test func everySystemHasAPictureOfItsOwn() {
        #expect(Set(MedicalSystem.allCases.map(\.icon)).count == MedicalSystem.allCases.count)
    }

    @Test(arguments: [(0, []), (1, [0..<1]), (2, [0..<2]), (4, [0..<2, 2..<4]), (5, [0..<1, 1..<3, 3..<5])])
    func tilesStandInPairsWithTheOddOneFirst(count: Int, rows: [Range<Int>]) {
        #expect(MosaicLayout.rows(count, isSingleColumn: false) == rows)
    }

    @Test func largeTextGetsOneTileARow() {
        #expect(MosaicLayout.rows(3, isSingleColumn: true) == [0..<1, 1..<2, 2..<3])
    }

    @Test func noTileGetsTooNarrow() {
        #expect(MosaicLayout.share(300, 1) == 0.6)
        #expect(MosaicLayout.share(1, 300) == 0.4)
        #expect(MosaicLayout.share(10, 10) == 0.5)
        #expect(MosaicLayout.share(0, 0) == 0.5)
    }

    @Test func aPageDoesNotRepeatItsOwnSystem() {
        let topic = StudyGroup(id: "1", name: "Apoptosis", systems: [.biochemistry, .pathology])
        #expect(topic.system(besides: nil) == .biochemistry)
        #expect(topic.system(besides: .pathology) == nil)
        #expect(topic.icon(place: .pathology) == .microscope)
        #expect(topic.icon(place: nil) == .dna)
        #expect(StudyGroup(id: "2", name: "Verbs").icon(place: nil) == .cards)
    }
}
