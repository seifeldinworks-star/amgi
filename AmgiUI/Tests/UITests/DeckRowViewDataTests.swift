//
//  DeckRowViewDataTests.swift
//  UITests
//

import Testing
@testable import UI

@Suite("DeckRowViewData")
struct DeckRowViewDataTests {
    @Test(arguments: [
        (205, 3, 76, ["205 new", "3 learning", "76 to review"]),
        (0, 3, 0, ["3 learning"]),
        (0, 0, 0, []),
    ])
    func countPartsNameOnlyTheKindsThatWait(new: Int, learning: Int, review: Int, expected: [String]) {
        let data = DeckRowViewData(
            id: 1, name: "Deck", fullName: "Deck",
            newCount: new, learnCount: learning, reviewCount: review,
            isFiltered: false, subdeckCount: 0
        )
        #expect(data.countParts == expected)
    }
}
