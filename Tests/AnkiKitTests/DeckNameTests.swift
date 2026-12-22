//
//  DeckNameTests.swift
//  AnkiKitTests
//

import AnkiKit
import Testing

struct DeckNameTests {
    @Test(arguments: [
        ("Books", "Books", nil),
        ("Languages::Korean", "Korean", "Languages"),
        ("Languages::📚 Vocab", "📚 Vocab", "Languages"),
        ("A::B::C::D", "D", "A › B › C"),
        ("::", "::", ""),
    ] as [(String, String, String?)])
    func splitsAName(name: String, last: String, parents: String?) {
        #expect(DeckName.last(name) == last)
        #expect(DeckName.parentPath(name) == parents)
        #expect(DeckInfo(id: DeckID(1), name: name).isTopLevel == (parents == nil))
    }

    /// The engine compares a preset's name as it is, so an escaped wildcard
    /// would match nothing.
    @Test func aPresetSearchEscapesOnlyQuotes() {
        #expect(DeckSearch.presetTerm("My \"big\" pre_set*") == "preset:\"My \\\"big\\\" pre_set*\"")
        #expect(DeckSearch.term("a_b") == "deck:\"a\\_b\"")
    }
}
