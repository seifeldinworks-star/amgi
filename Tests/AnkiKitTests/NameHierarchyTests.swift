//
//  NameHierarchyTests.swift
//  AnkiKitTests
//

import AnkiKit
import Testing

@Suite struct NameHierarchyTests {
    private let hierarchy = NameHierarchy(["#AK::Step1::Cardio", "#AK::Step1::Renal", "#AK::Step10", "#AK::Step2", "vocab"])

    @Test func aLevelNoTagStandsForIsStillThere() {
        #expect(hierarchy.children(of: nil) == ["#AK", "vocab"])
        #expect(hierarchy.children(of: "#AK") == ["#AK::Step1", "#AK::Step2", "#AK::Step10"])
        #expect(hierarchy.children(of: "#AK::Step1") == ["#AK::Step1::Cardio", "#AK::Step1::Renal"])
    }

    @Test func onlyLevelsWithNamesBelowThemOpen() {
        #expect(hierarchy.hasChildren("#AK::Step1"))
        #expect(!hierarchy.hasChildren("#AK::Step10"))
        #expect(!hierarchy.hasChildren("vocab"))
    }

    @Test func theWayBackEndsAtTheTop() {
        #expect(NameHierarchy.parent(of: "#AK::Step1::Cardio") == "#AK::Step1")
        #expect(NameHierarchy.parent(of: "#AK") == nil)
    }
}
