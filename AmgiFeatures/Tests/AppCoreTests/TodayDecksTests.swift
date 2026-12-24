//
//  TodayDecksTests.swift
//  AppCoreTests
//

import AnkiKit
import AppCore
import Foundation
import Testing

@Suite("Decks for today")
struct TodayDecksTests {
    private static func deck(
        _ id: Int64, _ name: String, _ reviews: Int, _ children: [DeckTreeNode] = []
    ) -> DeckTreeNode {
        DeckTreeNode(
            id: DeckID(id), name: DeckName.last(name), fullName: name,
            counts: DeckCounts(newCount: 0, learnCount: 0, reviewCount: reviews), children: children
        )
    }

    /// Two cards lie in "Medicine" itself.
    private let tree = [
        deck(1, "Medicine", 32, [
            deck(2, "Medicine::Heart", 20, [deck(3, "Medicine::Heart::Murmurs", 5), deck(4, "Medicine::Heart::ECG", 15)]),
            deck(5, "Medicine::Lungs", 10),
        ]),
        deck(6, "German", 7),
    ]

    private func turned(_ changes: [(Int64, Bool)]) -> TodayDecks {
        changes.reduce(into: TodayDecks()) { $0.turn(DeckID($1.0), on: $1.1, in: tree) }
    }

    private func ids(_ decks: [DeckTreeNode]) -> [Int64] { decks.map(\.id.rawValue) }

    @Test func everyDeckCountsUntilOneIsTurnedOff() {
        let today = TodayDecks()
        #expect(today.isEveryDeckOn)
        #expect(today.counts(in: tree).total == 39)
        #expect(ids(today.decks(in: tree)) == [1, 6])
        #expect(today.namesLeftOut(in: tree).isEmpty)
    }

    @Test func aDeckGoesWithEverythingBelowIt() {
        let today = turned([(1, false)])
        #expect(today.state(of: tree[0]) == .off)
        #expect(today.counts(in: tree).total == 7)
        #expect(ids(today.dueDecks(in: tree)) == [6])
        #expect(today.namesLeftOut(in: tree).count == 5)
    }

    @Test func withoutOneSubdeckTheOthersAreStudiedOnTheirOwn() {
        let today = turned([(3, false)])
        #expect(today.state(of: tree[0]) == .partly)
        // Studying "Medicine" or "Heart" would bring the murmurs back.
        #expect(ids(today.dueDecks(in: tree)) == [4, 5, 6])
        #expect(today.counts(in: tree).total == 32)
        #expect(today.namesLeftOut(in: tree) == ["Medicine", "Medicine::Heart", "Medicine::Heart::Murmurs"])
    }

    @Test func aSubdeckComesBackWithoutItsNeighbours() {
        let today = turned([(1, false), (3, true)])
        #expect(ids(today.decks(in: tree)) == [3, 6])
        #expect(today.counts(in: tree).total == 12)
    }

    @Test func aDeckBringsBackWhatWasOffBelowIt() {
        #expect(turned([(3, false), (5, false), (1, true)]).isEveryDeckOn)
        #expect(turned([(1, false), (1, true)]).isEveryDeckOn)
    }

    @Test func aDeckWithNothingLeftOnIsOff() {
        let today = turned([(2, false), (5, false)])
        #expect(today.state(of: tree[0]) == .off)
        #expect(today.counts(in: tree).total == 7)
    }

    @Test func allAtOnce() {
        var today = TodayDecks()
        today.turnAll(on: false, in: tree)
        #expect(today.decks(in: tree).isEmpty)
        #expect(today.counts(in: tree) == .zero)
        // One that came later.
        #expect(ids(today.decks(in: tree + [Self.deck(9, "New", 1)])) == [9])
        today.turnAll(on: true, in: tree)
        #expect(today.isEveryDeckOn)
    }

    @Test func theDailyLimitAboveHoldsForTheDecksLeftOn() {
        let capped = [Self.deck(1, "A", 6, [Self.deck(2, "A::B", 10), Self.deck(3, "A::C", 10)])]
        var today = TodayDecks()
        today.turn(DeckID(2), on: false, in: capped)
        #expect(today.counts(in: capped).total == 6)

        let done = [Self.deck(1, "A", 0, [Self.deck(2, "A::B", 10), Self.deck(3, "A::C", 10)])]
        #expect(today.counts(in: done).total == 0)
        #expect(today.dueDecks(in: done).isEmpty)
    }

    @Test func eachProfileKeepsItsOwnDecks() throws {
        let name = "today-decks-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let today = turned([(3, false), (6, false)])

        today.save(profileID: "a", to: defaults)
        #expect(TodayDecks.load(profileID: "a", from: defaults) == today)
        #expect(TodayDecks.load(profileID: "b", from: defaults).isEveryDeckOn)
        TodayDecks().save(profileID: "a", to: defaults)
        #expect(TodayDecks.load(profileID: "a", from: defaults).isEveryDeckOn)
    }
}
