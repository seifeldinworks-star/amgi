//
//  CollectionStore.swift
//  AppShared
//
//  Created by Vladimir Gusev on 11.07.2026.
//

import AnkiClients
public import AnkiKit
public import Dependencies
import Foundation
public import Observation

/// Single refresh authority for collection reads and the widgets. Screens key
/// `.task(id: store.generation)`, so an invalidation re-runs their load.
/// `AnkiBackend.onCardsChanged` calls `invalidateAll()` after every write;
/// only what goes around it (a sync, a replaced collection, the end of a
/// review) calls it by hand.
@Observable
@MainActor
public final class CollectionStore {
    /// Bumped by every invalidation.
    public private(set) var generation = 0

    /// Nonisolated so `CollectionStoreKey`'s lazy statics can be initialized
    /// from any thread.
    public nonisolated init(profileID: @escaping @MainActor @Sendable () -> String = ProfileScope.current) {
        self.profileID = profileID
    }

    private let profileID: @MainActor @Sendable () -> String

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient

    private struct Revision: Equatable {
        let profile: String
        let generation: Int
    }

    @ObservationIgnored private var widgetWrite: Task<Void, Never>?
    @ObservationIgnored private var cached: (revision: Revision, tree: [DeckTreeNode])?
    @ObservationIgnored private var inFlight: (revision: Revision, task: Task<[DeckTreeNode], any Error>)?

    /// Read-through deck tree. Concurrent callers share one fetch; a
    /// generation bump makes both the cache and any in-flight fetch stale.
    public func tree() async throws -> [DeckTreeNode] {
        let revision = Revision(profile: profileID(), generation: generation)
        if let cached, cached.revision == revision { return cached.tree }
        let task = fetch(revision)
        defer {
            if inFlight?.task == task { inFlight = nil }
        }
        let tree = try await task.value
        guard generation == revision.generation, profileID() == revision.profile else {
            throw CancellationError()
        }
        cached = (revision, tree)
        return tree
    }

    /// Starts reading the tree without waiting for it. At launch the main
    /// thread is busy with the first frame, and the engine works meanwhile.
    package func prefetchTree() {
        _ = fetch(Revision(profile: profileID(), generation: generation))
    }

    private func fetch(_ revision: Revision) -> Task<[DeckTreeNode], any Error> {
        if let inFlight, inFlight.revision == revision { return inFlight.task }
        let task = Task.detached(priority: .userInitiated) { [deckClient] in try await deckClient.fetchTree() }
        inFlight = (revision, task)
        return task
    }

    public func invalidateAll() {
        generation += 1
        widgetWrite?.cancel()
        widgetWrite = Task {
            // Many small changes in a row write the widgets once.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await writeWidgetSnapshot()
        }
    }

    /// For work in the background: iOS may suspend the app once it is done.
    package func widgetsWritten() async {
        await widgetWrite?.value
    }
}

private enum CollectionStoreKey: DependencyKey {
    // `static let` is initialized lazily by whichever thread touches it
    // first, which is not guaranteed to be the main thread. The old
    // `MainActor.assumeIsolated { ... }` would therefore trip "Incorrect
    // actor executor assumption" and abort the process if first resolved
    // from any Task.detached (there are 15+) or a background test.
    static let liveValue = CollectionStore()
    static let testValue = CollectionStore()
}

extension DependencyValues {
    public var collectionStore: CollectionStore {
        get { self[CollectionStoreKey.self] }
        set { self[CollectionStoreKey.self] = newValue }
    }
}
