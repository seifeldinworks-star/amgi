import AppCore
import BackgroundTasks
import Foundation
import OSLog
import Theme

/// Lets a sync go on after the user leaves the app or locks the phone. iOS
/// shows its progress meanwhile, with a button to stop it.
///
/// Needs iOS 26. Without it, or when iOS declines, the sync gets the usual
/// half minute.
@MainActor
package final class BackgroundRun {
    private static let identifier = "\(Bundle.main.bundleIdentifier ?? "").sync"

    /// Not `BGContinuedProcessingTask`, which iOS 18 does not have.
    private var task: BGTask?
    private var isRegistered = false
    /// Set while a sync runs.
    private var onExpire: (@MainActor () async -> Void)?

    var isRunning: Bool { task != nil }

    package nonisolated init() {}

    /// Has to be called while the app is on screen. `onExpire` stops the sync,
    /// which must lead to `end`. iOS calls it also when the user taps stop.
    func begin(onExpire: @escaping @MainActor () async -> Void) {
        guard #available(iOS 26.0, *) else { return }
        self.onExpire = onExpire
        // Registering twice is a crash.
        if !isRegistered {
            isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
                nonisolated(unsafe) let task = task
                MainActor.assumeIsolated { self.started(task) }
            }
        }
        let request = BGContinuedProcessingTaskRequest(
            identifier: Self.identifier, title: L("Syncing\u{2026}"), subtitle: L("Cards, images and sounds")
        )
        // Now or not at all. One that starts after the sync is of no use.
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            Log.sync.error("No background run: \(error)")
        }
    }

    /// iOS stops a run whose progress stands still.
    func report(_ fraction: Double, _ message: String) {
        guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
        task.progress.totalUnitCount = 1000
        task.progress.completedUnitCount = Int64(fraction * 1000)
        task.updateTitle(task.title, subtitle: message)
    }

    func end(success: Bool) {
        task?.setTaskCompleted(success: success)
        task = nil
        onExpire = nil
    }

    private func started(_ task: BGTask) {
        guard onExpire != nil else { return task.setTaskCompleted(success: true) }
        self.task = task
        task.expirationHandler = { Task { @MainActor in await self.onExpire?() } }
    }
}
