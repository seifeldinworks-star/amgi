import AnkiClients
import AnkiKit
import AnkiSync
import ConcurrencyExtras
import Dependencies
import Foundation
import Testing
@testable import WatchFeature

@MainActor
struct WatchDeckListModelTests {
    private struct Failure: Error {}

    private let tree = [
        DeckTreeNode(id: DeckID(rawValue: 1), name: " Medicine ", fullName: "Medicine", children: [
            DeckTreeNode(id: DeckID(rawValue: 2), name: "Heart", fullName: "Medicine::Heart"),
        ]),
        DeckTreeNode(id: DeckID(rawValue: 3), name: "Arabic", fullName: "Arabic"),
    ]

    private func model(
        account: SyncAccount = SyncAccount(server: "https://example.com", isSignedIn: true),
        sync: @escaping @Sendable () async throws -> Void = {},
        fullSync: @escaping @Sendable (SyncDirection, URL?) async throws -> Void = { _, _ in }
    ) -> WatchDeckListModel {
        withDependencies {
            $0.deckClient.fetchTree = { [tree] in tree }
            $0.syncClient.account = { account }
            $0.syncClient.sync = sync
            $0.syncClient.fullSync = fullSync
        } operation: {
            WatchDeckListModel()
        }
    }

    @Test func subdecksShowOnlyWhileTheirParentIsOpen() async {
        let model = model()
        await model.load()
        #expect(model.rows.map(\.name) == ["Medicine", "Arabic"])
        #expect(model.rows.map(\.hasChildren) == [true, false])
        model.toggle(DeckID(rawValue: 1))
        #expect(model.rows.map(\.name) == ["Medicine", "Heart", "Arabic"])
        #expect(model.rows.map(\.depth) == [0, 1, 0])
        model.toggle(DeckID(rawValue: 1))
        #expect(model.rows.map(\.name) == ["Medicine", "Arabic"])
    }

    @Test func aFailedLoadIsNotAnEmptyCollection() async {
        let model = withDependencies {
            $0.deckClient.fetchTree = { throw Failure() }
        } operation: {
            WatchDeckListModel()
        }
        await model.load()
        guard case .failed = model.state else {
            Issue.record("showed \(model.state)")
            return
        }
    }

    @Test func syncAsksForASignInFirst() async {
        let model = model(
            account: SyncAccount(server: "https://example.com"),
            sync: { Issue.record("Synced without a sign-in") }
        )
        await model.sync()
        #expect(model.destination == .login)
        #expect(!model.isSyncing)
    }

    @Test func replacingAsksFirstAndThenOnlyDownloads() async {
        let directions = LockIsolated<[SyncDirection]>([])
        let model = model(
            sync: { throw SyncError.fullSyncRequired },
            fullSync: { direction, _ in directions.withValue { $0.append(direction) } }
        )
        await model.sync()
        #expect(model.confirmsReplacing)
        #expect(model.syncError == nil)
        #expect(directions.value.isEmpty)
        await model.replaceWithServer()
        #expect(directions.value == [.download])
        #expect(model.rows.count == 2)
    }

    @Test func aFailedSyncTellsWhy() async {
        let model = model(sync: { throw SyncError.authFailed })
        await model.sync()
        #expect(model.syncError == SyncError.authFailed.localizedDescription)
        #expect(!model.isSyncing)
    }
}
