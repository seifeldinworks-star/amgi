//
//  NoteDraftTests.swift
//  BrowseFeatureTests
//

import AnkiKit
@testable import BrowseFeature
import Testing

struct NoteDraftTests {
    @Test func aSystemIsATagAmongTheOthers() {
        var draft = NoteDraft()
        draft.tags = "marked  high-yield"
        draft.toggle(.renal, for: .usmle)
        #expect(draft.tagList == ["marked", "high-yield", "#Amgi::USMLE::Renal"])
        #expect(draft.has(.renal, for: .usmle))
        #expect(!draft.has(.renal, for: .general))
        draft.toggle(.renal, for: .usmle)
        #expect(draft.tagList == ["marked", "high-yield"])
    }
}
