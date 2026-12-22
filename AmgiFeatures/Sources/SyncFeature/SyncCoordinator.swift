//
//  SyncCoordinator.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import Foundation
import SwiftUI
import Theme
#if canImport(UIKit)
import UIKit
#endif
import AppCore
package import AppShared
package import AnkiClients
import AnkiKit
import AnkiSync
package import Dependencies

@Observable @MainActor
package final class SyncCoordinator {
    enum SyncState: Sendable, Equatable {
        case idle
        case syncing(message: String)
        case syncingMedia(String)
        case success
        case error(String)
        case needsFullSync(SyncFullSyncRequirement)
        /// No server or no sign-in yet.
        case notSetUp
    }

    private(set) var state: SyncState = .idle
    private(set) var logEntries: [SyncLogEntry] = []
    private(set) var requiresLogin: Bool = false
    package private(set) var account = SyncAccount()

    var lastSuccessfulSync: Date? {
        lastSyncedAtUnix > 0 ? Date(timeIntervalSince1970: lastSyncedAtUnix) : nil
    }

    @ObservationIgnored @Dependency(\.syncClient) var syncClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var shortcutTask: Task<Void, Error>?
    @ObservationIgnored var defaults = UserDefaults.standard
    let lifecycle: CollectionLifecycle
    /// Set by `cancel()`. Distinct from `activeTask` because cancellation is
    /// advisory — the in-flight FFI call still runs to completion, so the
    /// task handle has to stay put to keep the re-entry gate shut.
    @ObservationIgnored private var isCancelling = false
    @ObservationIgnored private var mediaAbortTask: Task<Void, Never>?
    /// What the running sync is doing, shown in front of the engine's progress.
    @ObservationIgnored private var progressStep = ""
    #if canImport(UIKit)
    @ObservationIgnored private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    #endif
    @ObservationIgnored private var lifecycleObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private let mediaPollInterval: Duration
    @ObservationIgnored private let progressInterval: Duration?
    @ObservationIgnored private let backgroundRun: BackgroundRun?

    // Profile-scoped persisted state. Computed per access — the key embeds
    // the active profile id, and this coordinator is a singleton that
    // outlives in-app profile switches, so the key must never be captured.
    private var lastSyncedAtUnix: Double {
        get { defaults.double(forKey: SyncPreferences.Keys.lastCollectionSyncedAtForCurrentUser()) }
        set { defaults.set(newValue, forKey: SyncPreferences.Keys.lastCollectionSyncedAtForCurrentUser()) }
    }

    /// iOS stopped the last sync in the background. Outlives the app, which iOS
    /// may also close while it waits.
    private(set) var isInterrupted: Bool {
        get { defaults.bool(forKey: SyncPreferences.Keys.interruptedForCurrentUser()) }
        set { defaults.set(newValue, forKey: SyncPreferences.Keys.interruptedForCurrentUser()) }
    }

    private static let logCap = 100

    /// Nonisolated so `SyncCoordinatorKey`'s lazy statics can be initialized
    /// from any thread — a `static let` is initialized by whichever thread
    /// touches it first, so the old `MainActor.assumeIsolated` would abort
    /// the process on first resolution from a detached task or background
    /// test. Observer registration is main-actor work, so it hops.
    package nonisolated init(
        mediaPollInterval: Duration = .milliseconds(250),
        progressInterval: Duration? = .milliseconds(500),
        lifecycle: CollectionLifecycle = .shared,
        backgroundRun: BackgroundRun?
    ) {
        self.lifecycle = lifecycle
        self.backgroundRun = backgroundRun
        self.progressInterval = progressInterval
        self.mediaPollInterval = mediaPollInterval
        Task { @MainActor [self] in registerLifecycleObservers() }
    }

    /// `isolated deinit` so the observer tokens can be plain main-actor state
    /// instead of `nonisolated(unsafe)` — a nonisolated `deinit` was the only
    /// thing reading them from off the actor, and it is the only reason the
    /// array carried an unchecked escape hatch.
    ///
    /// Tokens from addObserver(forName:object:queue:) were previously
    /// discarded, so the observers outlived any non-singleton instance
    /// and kept calling into a dead coordinator.
    isolated deinit {
        for token in lifecycleObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    /// Consumes a pending cancellation: resets state to idle and returns
    /// true if `cancel()` was called while this operation was in flight.
    private func finishCancellationIfNeeded() -> Bool {
        guard isCancelling else { return false }
        isCancelling = false
        appendLog("Sync cancelled", level: .warning)
        state = .idle
        return true
    }

    private func admit() -> Bool {
        lifecycle.beginSync { [weak self] in await self?.cancelAndWait() }
    }

    package func runShortcut() async throws {
        try Task.checkCancellation()
        guard admit() else { throw SyncError.other(L("Sync already in progress")) }
        let task = Task {
            try Task.checkCancellation()
            try await syncClient.sync()
            store.invalidateAll()
            try Task.checkCancellation()
            lastSyncedAtUnix = Date().timeIntervalSince1970
            await store.widgetsWritten()
        }
        shortcutTask = task
        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        await mediaAbortTask?.value
        mediaAbortTask = nil
        shortcutTask = nil
        lifecycle.endSync()
        return try result.get()
    }

    private func launch(_ operation: @escaping @MainActor () async -> Void) {
        backgroundRun?.begin { [weak self] in await self?.interrupt() }
        activeTask = Task {
            if !finishCancellationIfNeeded() { await operation() }
            await mediaAbortTask?.value
            mediaAbortTask = nil
            activeTask = nil
            isCancelling = false
            lifecycle.endSync()
            backgroundRun?.end(success: state == .success)
        }
    }

    /// iOS takes away the time to run. Stopping in order keeps what is copied.
    func interrupt() async {
        guard activeTask != nil, !isCancelling else { return }
        isInterrupted = true
        await cancelAndWait()
    }

    /// Goes on with a sync that iOS stopped, now that the user is back.
    func resumeIfInterrupted() async {
        guard isInterrupted else { return }
        await waitForSync()
        // A second call may have waited too.
        guard isInterrupted else { return }
        isInterrupted = false
        await startSync()
    }

    func startSync() async {
        guard admit() else {
            appendLog("Sync already in progress", level: .warning)
            return
        }

        clearLog()
        state = .syncing(message: L("Connecting…"))
        appendLog("Starting sync")

        run(L("Syncing…")) { try await self.syncClient.sync() }
    }

    func confirmFullSync(direction: SyncDirection) async {
        guard case .needsFullSync = state else {
            appendLog("Cannot confirm full sync: none is needed", level: .warning)
            return
        }

        guard admit() else { return }
        let label = direction == .upload ? L("Uploading collection") : L("Downloading collection")
        state = .syncing(message: label)
        if direction == .upload {
            appendLog("Full sync started: upload")
        } else {
            appendLog("Full sync started: download")
        }

        let safetyFolder = BackupLibrary.backups(profileName: AccountStore.shared.current.displayName).folder
        run(label) { try await self.syncClient.fullSync(direction, safetyFolder) }
    }

    func mergeFullSync() async {
        guard case .needsFullSync = state else {
            appendLog("Cannot merge: no full sync is needed", level: .warning)
            return
        }

        guard admit() else { return }
        state = .syncing(message: L("Preparing merge..."))
        appendLog("Merge started")

        run(L("Preparing merge...")) {
            try await self.syncClient.merge { step in
                Task { @MainActor in self.showMergeStep(step.title) }
            }
        }
    }

    /// Every sync from the app: `work` is the engine's step, and the images,
    /// the time stamp, the refresh and the errors are the same for all.
    private func run(_ step: String, _ work: @escaping @MainActor () async throws -> Void) {
        requiresLogin = false
        launch { [self] in
            do {
                do {
                    // Also after an error: a merge can fail after its first half.
                    defer { store.invalidateAll() }
                    try await showingProgress(step, work)
                }
                let mediaFailure = try await awaitMediaCompletion(using: syncClient)
                lastSyncedAtUnix = Date().timeIntervalSince1970
                report(mediaFailure: mediaFailure)
                await store.widgetsWritten()
            } catch {
                fail(error)
            }
        }
    }

    private func fail(_ error: any Error) {
        // The backup is the way back to the cards, so a cancelled merge says so too.
        var keepsBackup = false
        if case SyncError.mergeFailed(_, _, .some) = error { keepsBackup = true }
        guard keepsBackup || !finishCancellationIfNeeded() else { return }
        switch error {
        case SyncError.fullSyncRequired:
            appendLog("Server requires a full sync", level: .warning)
            state = .needsFullSync(.diverged)
        case SyncError.fullUploadRequired:
            appendLog("Server requires a full upload", level: .warning)
            state = .needsFullSync(.serverEmpty)
        case SyncError.authFailed:
            appendLog("Authentication failed", level: .error)
            requiresLogin = true
            state = .error(L("Your sign-in no longer works. Sign in again."))
        default:
            appendLog("Sync failed: \(error.localizedDescription)", level: .error)
            state = .error(error.localizedDescription)
        }
    }

    /// Stops a running sync before the credentials go.
    package func signOut(forgettingServer: Bool) {
        cancel()
        isInterrupted = false
        syncClient.signOut(forgettingServer)
        refreshAccount()
        appendLog("Signed out")
        state = .idle
        requiresLogin = false
    }

    /// Screens that show the account call this as they appear.
    package func refreshAccount() {
        account = syncClient.account()
    }

    /// Starts a sync, or asks for the server and sign-in it needs.
    package func startOrSetUp() async {
        refreshAccount()
        guard account.canSync else {
            state = .notSetUp
            return
        }
        await startSync()
    }

    /// The user closed the setup prompt. The next tap on Sync shows it again.
    func dismissSetUp() {
        if state == .notSetUp { state = .idle }
    }

    /// Called after an in-app profile switch, once the scoping anchor has
    /// flipped: drop the old profile's transient state.
    package func resetForProfileSwitch() {
        cancel()
        clearLog()
        requiresLogin = false
        state = .idle
        refreshAccount()
    }

    /// Requests cancellation.
    ///
    /// The engine is asked to abort its network step, but the RPC still
    /// returns in its own time. What matters is that
    /// `activeTask` is *not* cleared here: doing so re-opened the re-entry
    /// gate in `startSync`, letting a second sync start while the first was
    /// still mutating the collection. Both then serialized behind the
    /// backend lock and a stale full-download could land after a newer
    /// operation — collection-level data loss. The task clears itself when
    /// the in-flight work actually finishes.
    package func cancel() {
        if let shortcutTask {
            guard mediaAbortTask == nil else { return }
            shortcutTask.cancel()
            mediaAbortTask = Task { try? await syncClient.abortSync() }
            return
        }
        guard activeTask != nil, !isCancelling else { return }
        isCancelling = true
        activeTask?.cancel()
        let abort: @Sendable () async throws -> Void
        if case .syncing = state {
            appendLog("Cancelling sync", level: .warning)
            abort = syncClient.abortSync
        } else if case .syncingMedia = state {
            appendLog("Media sync cancelled", level: .warning)
            abort = syncClient.abortMediaSync
        } else {
            return
        }
        mediaAbortTask = Task { [weak self] in
            do {
                try await abort()
            } catch {
                self?.appendLog(
                    "Failed to abort sync: \(error.localizedDescription)",
                    level: .error
                )
            }
        }
    }

    package func cancelAndWait() async {
        cancel()
        await waitForSync()
    }

    func waitForSync() async {
        if let shortcutTask {
            _ = await shortcutTask.result
            await mediaAbortTask?.value
        } else {
            await activeTask?.value
        }
    }

    // MARK: - Log helpers (used by all behaviors)

    func appendLog(_ message: String.LocalizationValue, level: SyncLogEntry.Level = .info) {
        let entry = SyncLogEntry(message: L(message), level: level)
        logEntries.append(entry)
        if logEntries.count > Self.logCap {
            logEntries.removeFirst(logEntries.count - Self.logCap)
        }
    }

    func clearLog() {
        logEntries.removeAll()
    }
}

private extension SyncCoordinator {
    func awaitMediaCompletion(using client: SyncClient) async throws -> String? {
        do {
            try await waitForMediaCompletion(using: client)
            return nil
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            return error.localizedDescription
        }
    }

    /// Runs `work` and shows after each step how far the engine is with it.
    func showingProgress(_ step: String, _ work: () async throws -> Void) async throws {
        progressStep = step
        guard let progressInterval else { return try await work() }
        let poll = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: progressInterval)
                guard !Task.isCancelled, case .syncing = state else { continue }
                guard let progress = try? syncClient.progress() else { continue }
                state = .syncing(message: "\(progressStep) \(Self.detail(of: progress))")
            }
        }
        defer { poll.cancel() }
        try await work()
    }

    func showMergeStep(_ message: String) {
        guard case .syncing = state else { return }
        progressStep = message
        state = .syncing(message: message)
    }

    static func detail(of progress: SyncProgress) -> String {
        switch progress {
        case .changes(let text): text
        case .transfer(let done, let total):
            "\(done.formatted(.byteCount(style: .file))) / \(total.formatted(.byteCount(style: .file)))"
        }
    }

    func report(mediaFailure: String?) {
        guard let mediaFailure else {
            isInterrupted = false
            appendLog("Sync complete")
            state = .success
            return
        }
        appendLog("Collection synced; media sync failed: \(mediaFailure)", level: .error)
        state = .error(L("Collection synced, but media failed: \(mediaFailure)"))
    }

    static func mediaProgressMessage(_ progress: MediaSyncProgress?) -> String {
        guard let progress else { return L("Syncing media\u{2026}") }
        guard !progress.added.isEmpty else { return "\(L("Syncing media\u{2026}")) \(progress.checked)" }
        return "\(progress.checked) \u{00B7} \(progress.added)"
    }

    func waitForMediaCompletion(using client: SyncClient) async throws {
        while true {
            try Task.checkCancellation()
            let status = try await client.mediaSyncStatus()
            try Task.checkCancellation()
            guard status.active else { return }

            let message = Self.mediaProgressMessage(status.progress)
            state = .syncingMedia(message)
            if let fraction = status.progress?.fraction { backgroundRun?.report(fraction, message) }
            try await Task.sleep(for: mediaPollInterval)
        }
    }

    func registerLifecycleObservers() {
        #if canImport(UIKit)
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.beginBackgroundExecutionIfNeeded()
            }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.endBackgroundExecutionIfNeeded()
            }
        })
        // Not `willEnterForeground`: iOS grants a background run only to the active app.
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.resumeIfInterrupted()
            }
        })
        #endif
    }

    func beginBackgroundExecutionIfNeeded() {
        #if canImport(UIKit)
        let isSyncing: Bool
        switch state {
        case .syncing, .syncingMedia: isSyncing = true
        default: isSyncing = false
        }
        guard isSyncing, backgroundTaskID == .invalid, backgroundRun?.isRunning != true else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "AmgiSync") { [weak self] in
            // Stop first: ending the task lets the system suspend the app,
            // which would leave the sync cut off in the middle.
            Task { @MainActor in
                if self?.backgroundRun?.isRunning != true { await self?.interrupt() }
                self?.endBackgroundExecutionIfNeeded()
            }
        }
        appendLog("Moved to the background during sync. Asking iOS for more time.")
        #endif
    }

    func endBackgroundExecutionIfNeeded() {
        #if canImport(UIKit)
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
        appendLog("Back in the foreground. Background time released.")
        #endif
    }
}

private enum SyncCoordinatorKey: DependencyKey {
    static let liveValue = SyncCoordinator(backgroundRun: BackgroundRun())
    static let testValue = SyncCoordinator(lifecycle: CollectionLifecycle(), backgroundRun: nil)
}

extension DependencyValues {
    package var syncCoordinator: SyncCoordinator {
        get { self[SyncCoordinatorKey.self] }
        set { self[SyncCoordinatorKey.self] = newValue }
    }
}
