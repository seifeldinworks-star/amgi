import AppCore
import Dependencies
import Foundation

@MainActor
package struct CollectionTransition {
    package enum Failure: Error { case rollback }

    var available: () -> Bool
    var begin: (_ switching: Bool) -> Bool
    var revokeSnapshots: () throws -> Void
    var drain: @MainActor () async -> Void
    var finish: (_ replaced: Bool) -> Void
    var markAvailable: () -> Void
    var markUnavailable: () -> Void
    var selectedID: () -> String
    var contains: (String) -> Bool
    var removeFiles: (String) throws -> Void
    var resetSpotlight: (String) -> Void

    package static var live: Self {
        let lifecycle = CollectionLifecycle.shared
        @Dependency(\.collectionStore) var collectionStore
        return Self(
            available: { lifecycle.current != nil },
            begin: { switching in
                guard lifecycle.beginTransition() else { return false }
                if switching { WordSpotlightController.shared.clearForProfileSwitch() }
                return true
            },
            revokeSnapshots: invalidateWidgetSnapshots,
            drain: { await lifecycle.drain() },
            finish: { replaced in
                collectionStore.invalidateAll()
                lifecycle.finishTransition(collectionUnchanged: !replaced)
                if replaced, lifecycle.current != nil { Task { await WordSpotlightController.shared.refresh() } }
            },
            markAvailable: { lifecycle.markAvailable() },
            markUnavailable: { lifecycle.markUnavailable() },
            selectedID: { AccountStore.shared.selectedID },
            contains: { id in AccountStore.shared.accounts.contains { $0.id == id } },
            removeFiles: { id in
                try CollectionFiles.remove(in: AccountStore.collectionRoot, profileID: id)
            },
            resetSpotlight: { WordSpotlightController.shared.reset(profileID: $0) }
        )
    }

    /// Deletes the collection and sign-in of the active profile. It never
    /// closes a collection that could not be opened.
    package func reset(
        profileID: String,
        close: @MainActor () async throws -> Void,
        clearCredentials: (String) throws -> Void
    ) async throws {
        let needsClose = available()
        guard selectedID() == profileID, begin(false) else { throw CancellationError() }
        defer { finish(false) }
        try await stopActivity()
        guard selectedID() == profileID, contains(profileID) else { throw CancellationError() }
        if needsClose { try await close() }
        markUnavailable()
        guard selectedID() == profileID else { throw CancellationError() }
        try removeFiles(profileID)
        resetSpotlight(profileID)
        try clearCredentials(profileID)
    }

    /// Puts another collection in place of the open one, in the same profile.
    /// A failed `replace` must leave the previous collection open.
    func replaceCollection(_ replace: @MainActor () async throws -> Void) async throws {
        guard begin(false) else { throw CancellationError() }
        var replaced = false
        defer { finish(replaced) }
        try await stopActivity()
        try await replace()
        markAvailable()
        replaced = true
    }

    package func switchProfile(
        from previous: String,
        to target: String,
        close: @MainActor () async throws -> Void,
        open: @MainActor (String) async throws -> Void,
        commit: () -> Void
    ) async throws -> Bool {
        guard previous != target, available(), begin(true) else { return false }
        defer { finish(true) }
        try await stopActivity()
        guard selectedID() == previous, contains(target) else { return false }
        try await close()
        do {
            try await open(target)
        } catch {
            do {
                try await open(previous)
            } catch {
                markUnavailable()
                throw Failure.rollback
            }
            throw error
        }
        commit()
        return true
    }

    private func stopActivity() async throws {
        try revokeSnapshots()
        await drain()
    }
}
