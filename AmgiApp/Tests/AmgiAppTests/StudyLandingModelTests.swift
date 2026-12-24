//
//  StudyLandingModelTests.swift
//  AmgiAppTests
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import Testing
@testable import ReaderFeature

@MainActor
struct StudyLandingModelTests {
    private struct Failure: Error {}

    @Test func onlyTodaysDecksAreDue() async {
        let profile = UUID().uuidString
        func deck(_ id: Int64, _ name: String, _ due: Int, _ children: [DeckTreeNode] = []) -> DeckTreeNode {
            DeckTreeNode(
                id: DeckID(id), name: name, fullName: name,
                counts: DeckCounts(newCount: 0, learnCount: 0, reviewCount: due), children: children
            )
        }
        let tree = [
            deck(1, "Medicine", 30, [deck(2, "Medicine::Heart", 20), deck(3, "Medicine::Lungs", 10)]),
            deck(4, "German", 90),
        ]
        var today = TodayDecks()
        today.turn(DeckID(2), on: false, in: tree)
        today.turn(DeckID(4), on: false, in: tree)
        today.save(profileID: profile)
        defer { TodayDecks().save(profileID: profile) }
        await withDependencies {
            $0.deckClient.fetchTree = { tree }
            $0.statsClient.studyPace = { StudyPace() }
        } operation: {
            let store = CollectionStore(profileID: { profile })
            await withDependencies {
                $0.collectionStore = store
            } operation: {
                let model = StudyLandingModel()
                await model.load()
                guard case let .loaded(summary, decks) = model.contentState else {
                    Issue.record("showed \(model.contentState)")
                    return
                }
                #expect(summary.totalDue == 10)
                #expect(decks.map(\.id) == [3])
            }
        }
    }

    @Test func decksThatDoNotLoadAreNotCalledMissing() async {
        await withDependencies {
            $0.deckClient.fetchTree = { throw Failure() }
        } operation: {
            let store = CollectionStore()
            await withDependencies {
                $0.collectionStore = store
            } operation: {
                let model = StudyLandingModel()
                await model.load()
                guard case .failed = model.contentState else {
                    Issue.record("showed \(model.contentState)")
                    return
                }
            }
        }
    }
}
