//
//  StudyLandingModelTests.swift
//  AmgiAppTests
//

import AnkiClients
import AppShared
import Dependencies
import Testing
@testable import ReaderFeature

@MainActor
struct StudyLandingModelTests {
    private struct Failure: Error {}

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
