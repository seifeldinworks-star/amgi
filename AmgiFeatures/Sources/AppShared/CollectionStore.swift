//
//  CollectionStore.swift
//  AppShared
//
//  Created by Vladimir Gusev on 11.07.2026.
//

import AnkiClients
public import AnkiKit
package import AppCore
public import Dependencies
import Foundation
public import Observation
import Sharing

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
    @ObservationIgnored @Dependency(\.statsClient) private var statsClient

    @ObservationIgnored private var widgetWrite: Task<Void, Never>?
    private let trees = SharedRead<[DeckTreeNode]>()
    private let reviewYears = SharedRead<GraphsSnapshot>()
    private let paces = SharedRead<StudyPace>()

    private var revision: Revision { Revision(profile: profileID(), generation: generation) }

    public func tree() async throws -> [DeckTreeNode] {
        try await trees.value(at: { revision }, read: deckClient.fetchTree)
    }

    /// Starts reading the tree without waiting for it. At launch the main
    /// thread is busy with the first frame, and the engine works meanwhile.
    package func prefetchTree() {
        _ = trees.start(at: revision, read: deckClient.fetchTree)
    }

    /// The decks that count as due today. After a change, `invalidateAll()`
    /// makes every screen count again.
    package var todayDecks: TodayDecks {
        get { .load(profileID: profileID()) }
        set { newValue.save(profileID: profileID()) }
    }

    /// The last year of reviews in the whole collection. The Library, the
    /// statistics and the widgets all show it, and reading it is slow.
    package func reviewYear() async throws -> GraphsSnapshot {
        try await reviewYears.value(at: { revision }) { [statsClient] in
            try await statsClient.fetchGraphs("", StreakCalculator.window)
        }
    }

    /// The days in a row in these reviews. A missed day a week is forgiven
    /// unless the user turned that off.
    package func streak(in reviews: [Int: ReviewCountsAndTimes.Reviews]) async throws -> DayStreak {
        @Shared(.streakFreeze) var streakFreeze
        return try await statsClient.streak(reviews.mapValues(\.total), streakFreeze)
    }

    /// How long the user's cards take. Nil when it cannot be read: the screens
    /// then leave the time out.
    package func pace() async -> StudyPace? {
        try? await paces.value(at: { revision }, read: statsClient.studyPace)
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

private struct Revision: Equatable {
    let profile: String
    let generation: Int
}

/// Something read from the collection and kept until the collection changes.
/// Everyone who asks meanwhile shares one read.
@MainActor
private final class SharedRead<Value: Sendable> {
    private var latest: (revision: Revision, quarterHour: Int, task: Task<Value, any Error>)?

    nonisolated init() {}

    func start(at revision: Revision, read: @escaping @Sendable () async throws -> Value) -> Task<Value, any Error> {
        // Anki's new day starts on the hour, so nothing is kept past it.
        let quarterHour = Int(Date.now.timeIntervalSince1970 / (15 * 60))
        if let latest, latest.revision == revision, latest.quarterHour == quarterHour { return latest.task }
        let task = Task.detached(priority: .userInitiated) { try await read() }
        latest = (revision, quarterHour, task)
        return task
    }

    /// Throws `CancellationError` when the collection changed during the read.
    func value(
        at revision: () -> Revision, read: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let asked = revision()
        let task = start(at: asked, read: read)
        do {
            let value = try await task.value
            guard revision() == asked else { throw CancellationError() }
            return value
        } catch {
            if latest?.task == task { latest = nil }
            throw error
        }
    }
}

private enum CollectionStoreKey: DependencyKey {
    // `static let` is initialized lazily by whichever thread touches it
    // first, which is not guaranteed to be the main thread. The old
    // `MainActor.assumeIsolated { ... }` would therefore trip "Incorrect
    // actor executor assumption" and abort the process if first resolved
    // from any Task.detached (there are 15+) or a background test.
    static let liveValue = CollectionStore()
    // Made per test: one test must not see what another one read.
    static var testValue: CollectionStore { CollectionStore() }
}

extension DependencyValues {
    public var collectionStore: CollectionStore {
        get { self[CollectionStoreKey.self] }
        set { self[CollectionStoreKey.self] = newValue }
    }
}
