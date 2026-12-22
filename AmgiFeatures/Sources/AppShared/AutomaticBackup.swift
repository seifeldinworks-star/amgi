//
//  AutomaticBackup.swift
//  AppShared
//

import AnkiClients
import AppCore
import Dependencies
package import Foundation
import Observation
import Sharing
#if canImport(UIKit)
import UIKit
#endif

/// Backs up the cards when the app leaves the screen: the day's answers are in
/// by then, and nobody waits for it.
@MainActor
@Observable
package final class AutomaticBackup {
    package static let shared = AutomaticBackup()

    /// Why the last attempt failed. Nil once a backup worked again.
    package private(set) var failure: String?

    @ObservationIgnored @Dependency(\.collectionClient) private var client
    @ObservationIgnored @Shared(.automaticBackups) private var interval
    @ObservationIgnored private let lifecycle: CollectionLifecycle
    @ObservationIgnored private let library: @MainActor () -> BackupLibrary
    @ObservationIgnored private var isRunning = false
    #if canImport(UIKit)
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    #endif

    init(
        lifecycle: CollectionLifecycle = .shared,
        library: @escaping @MainActor () -> BackupLibrary = {
            .automatic(profileName: AccountStore.shared.current.displayName)
        }
    ) {
        self.lifecycle = lifecycle
        self.library = library
    }

    /// Asks iOS for the time to finish, which it takes back after some seconds.
    package func runInBackground() {
        #if canImport(UIKit)
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "AmgiBackup") { [weak self] in
            self?.endBackgroundTask()
        }
        Task {
            await runIfDue()
            endBackgroundTask()
        }
        #endif
    }

    #if canImport(UIKit)
    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
    #endif

    package func runIfDue(now: Date = .now) async {
        guard !isRunning, interval != .off, lifecycle.current != nil else { return }
        isRunning = true
        defer { isRunning = false }
        let library = self.library()
        do {
            try library.prepareForAutomaticBackups()
            // A date in the future comes from a clock that was wrong.
            let last = library.entries().first { $0.date <= now }?.date
            guard interval.isDue(last: last, now: now) else { return }
            let before = Set(library.entries().map(\.url))
            do {
                let isNew = try await lifecycle.access { _ in try await client.createBackup(library.folder) }
                if isNew { failure = nil }
            } catch {
                // What a full disk cut off can look whole.
                for entry in library.entries() where !before.contains(entry.url) { try? library.delete(entry) }
                throw error
            }
        } catch is CancellationError {
            // The profile is being switched. The next time will do.
        } catch {
            failure = error.localizedDescription
        }
    }
}
