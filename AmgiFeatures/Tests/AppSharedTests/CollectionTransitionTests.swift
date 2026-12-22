import Foundation
import Testing
@testable import AppShared

@MainActor
@Suite struct CollectionTransitionTests {
    private enum Failure: Error { case close, remove, credentials, open }

    @MainActor private final class Session {
        var events: [String] = []
        var selected = "old"
        var openID: String? = "old"
        var available = true
        var admitted = true
        var registered = true
        var failClose = false
        var failRemoval = false
        var failCredentials = false
        var failedOpens = Set<String>()
        var removeDuringDrain = false

        var transition: CollectionTransition {
            CollectionTransition(
                available: { self.available },
                begin: { _ in self.events.append("begin"); return self.admitted },
                revokeSnapshots: {},
                drain: {
                    self.events.append("drain")
                    if self.removeDuringDrain { self.registered = false }
                },
                finish: { self.events.append($0 ? "finish, replaced" : "finish") },
                markAvailable: { self.available = true; self.events.append("available") },
                markUnavailable: { self.available = false; self.events.append("unavailable") },
                selectedID: { self.selected },
                contains: { $0 == "old" || self.registered },
                removeFiles: { id in
                    self.events.append("remove \(id)")
                    if self.failRemoval { throw Failure.remove }
                },
                resetSpotlight: { self.events.append("spotlight \($0)") }
            )
        }

        func close() throws {
            events.append("close")
            if failClose { throw Failure.close }
            openID = nil
        }

        func reset() async throws {
            func clearCredentials(_ id: String) throws {
                events.append("credentials \(id)")
                if failCredentials { throw Failure.credentials }
            }
            try await transition.reset(
                profileID: "old", close: close, clearCredentials: clearCredentials
            )
        }

        func switchProfile() async throws -> Bool {
            try await transition.switchProfile(
                from: "old", to: "new", close: close,
                open: { id in
                    self.events.append("open \(id)")
                    if self.failedOpens.contains(id) { throw Failure.open }
                    self.openID = id
                },
                commit: { self.selected = "new"; self.events.append("commit") }
            )
        }
    }

    @Test func staleConfirmationCannotResetAnotherProfile() async {
        let s = Session()
        s.selected = "new"
        await #expect(throws: CancellationError.self) { try await s.reset() }
        #expect(s.events.isEmpty)
    }

    @Test func failedSnapshotRevocationLeavesCollectionOpen() async {
        let session = Session()
        var transition = session.transition
        transition.revokeSnapshots = { throw Failure.remove }
        await #expect(throws: Failure.remove) {
            _ = try await transition.switchProfile(
                from: "old", to: "new", close: session.close,
                open: { _ in Issue.record("Unexpected open") }, commit: { Issue.record("Unexpected commit") }
            )
        }
        #expect(session.openID == "old" && session.events.last == "finish, replaced")
    }

    @Test func failedCloseAbortsReset() async {
        let s = Session()
        s.failClose = true
        await #expect(throws: Failure.close) { try await s.reset() }
        #expect(s.events == ["begin", "drain", "close", "finish"])
        #expect(s.available)
    }

    @Test func failedRemovalBlocksActivityAndAllowsRecoveryWithoutClosingTwice() async throws {
        let s = Session()
        s.failRemoval = true
        await #expect(throws: Failure.remove) { try await s.reset() }
        #expect(!s.available)
        #expect(s.events == ["begin", "drain", "close", "unavailable", "remove old", "finish"])
        #expect(try await s.switchProfile() == false)
        s.failRemoval = false
        s.events.removeAll()
        try await s.reset()
        #expect(s.events == ["begin", "drain", "unavailable", "remove old", "spotlight old", "credentials old", "finish"])
    }

    @Test func startupRecoveryPropagatesRemovalAndCredentialErrors() async {
        let s = Session()
        s.available = false
        s.failRemoval = true
        await #expect(throws: Failure.remove) { try await s.reset() }
        #expect(s.events == ["begin", "drain", "unavailable", "remove old", "finish"])
        s.failRemoval = false
        s.failCredentials = true
        await #expect(throws: Failure.credentials) { try await s.reset() }
        #expect(Array(s.events.suffix(2)) == ["credentials old", "finish"])
    }

    @Test func rejectedTransitionDoesNotFinishAnotherOwnersGate() async throws {
        let s = Session()
        s.admitted = false
        #expect(try await s.switchProfile() == false)
        await #expect(throws: CancellationError.self) { try await s.reset() }
        #expect(s.events == ["begin", "begin"])
    }

    @Test func failedCloseOrDisappearingTargetNeverChangesIdentity() async throws {
        let s = Session()
        s.failClose = true
        await #expect(throws: Failure.close) { _ = try await s.switchProfile() }
        #expect(s.events == ["begin", "drain", "close", "finish, replaced"])
        s.events.removeAll()
        s.removeDuringDrain = true
        #expect(try await s.switchProfile() == false)
        #expect(s.events == ["begin", "drain", "finish, replaced"])
        #expect(s.openID == "old" && s.selected == "old")
    }

    @Test func targetFailureActuallyReopensPreviousCollection() async {
        let s = Session()
        s.failedOpens = ["new"]
        await #expect(throws: Failure.open) { _ = try await s.switchProfile() }
        #expect(s.events == ["begin", "drain", "close", "open new", "open old", "finish, replaced"])
        #expect(s.openID == "old" && s.selected == "old" && s.available)
    }

    @Test func doubleFailurePreservesSelectionAndMarksUnavailable() async {
        let s = Session()
        s.failedOpens = ["old", "new"]
        await #expect(throws: CollectionTransition.Failure.rollback) { _ = try await s.switchProfile() }
        #expect(s.events == ["begin", "drain", "close", "open new", "open old", "unavailable", "finish, replaced"])
        #expect(s.openID == nil && s.selected == "old" && !s.available)
    }

    @Test func switchCommitsOnlyAfterSuccessfulOpen() async throws {
        let s = Session()
        #expect(try await s.switchProfile())
        #expect(s.events == ["begin", "drain", "close", "open new", "commit", "finish, replaced"])
        #expect(s.openID == "new" && s.selected == "new")
    }

    @Test func replacingTheCollectionRefreshesTheAppOnlyWhenItWorked() async throws {
        let s = Session()
        s.available = false
        await #expect(throws: Failure.open) { try await s.transition.replaceCollection { throw Failure.open } }
        #expect(s.events == ["begin", "drain", "finish"] && !s.available)
        s.events.removeAll()
        try await s.transition.replaceCollection {}
        #expect(s.events == ["begin", "drain", "available", "finish, replaced"])
    }
}
