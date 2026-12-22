import AnkiBackend
import AnkiKit
import AnkiServices
import AppCore
import Dependencies
import Foundation
import Theme
#if canImport(UIKit)
import UIKit
#endif

/// Runs one import from start to finish: a deck package is added to the
/// collection, a collection package replaces it.
@Observable @MainActor
final class PackageImportModel {
    enum Phase: Equatable {
        case ready
        /// The file has other progress for this many cards that are already here.
        case asking(cards: Int)
        case running(detail: String?)
        case finished(summary: String)
        case failed(String)
    }

    let url: URL
    let kind: PackageKind
    var keepsProgress = true
    var keepsDeckOptions = true
    private(set) var phase = Phase.ready
    private(set) var isCancelling = false

    @ObservationIgnored @Dependency(\.importExportService) private var service
    @ObservationIgnored private var ranOutOfBackgroundTime = false

    init(url: URL, kind: PackageKind) {
        self.url = url
        self.kind = kind
    }

    var isRunning: Bool {
        if case .running = phase { true } else { false }
    }

    var isFinished: Bool {
        if case .finished = phase { true } else { false }
    }

    var fileSize: Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    }

    /// Free space when it is smaller than the file. A repeated import can
    /// still fit, because pictures that are already here are skipped.
    var shortFreeSpace: Int64? {
        let free = try? URL.documentsDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        guard let free, let fileSize, free < fileSize else { return nil }
        return free
    }

    /// `takesProgress` is the answer to `.asking`.
    func run(takesProgress: Bool? = nil) async {
        guard !isRunning else { return }
        phase = .running(detail: nil)
        ranOutOfBackgroundTime = false
        let release = keepAwake()
        let progress = Task { await reportProgress() }
        let result: Result<Phase, any Error>
        do { result = .success(try await importPackage(takesProgress)) } catch { result = .failure(error) }
        progress.cancel()
        release()
        isCancelling = false

        switch result {
        case .success(let next):
            phase = next
        case .failure where ranOutOfBackgroundTime:
            phase = .failed(L("Anki Premium was in the background for too long, so the import stopped. Import the file again and keep Anki Premium open. Pictures that were already copied are skipped."))
        case .failure(let error as BackendError) where error.kind == .interrupted:
            phase = .ready
        case .failure(let error):
            phase = .failed(error.localizedDescription)
        }
    }

    func cancel() {
        guard isRunning, !isCancelling else { return }
        isCancelling = true
        try? service.abort()
    }

    private func importPackage(_ takesProgress: Bool?) async throws -> Phase {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        // The engine reads the file where it is. A copy would need the size
        // of the deck a second time.
        let (service, url) = (service, url)
        let safetyFolder = BackupLibrary.backups(profileName: AccountStore.shared.current.displayName).folder
        switch kind {
        case .deck:
            return try await CollectionLifecycle.shared.access { _ in
                try await importDeck(takesProgress, safetyFolder: safetyFolder)
            }
        case .collection:
            try await CollectionTransition.live.replaceCollection {
                try await backendOffload {
                    try readInPlace(url) { try service.restoreCollection($0.path, safetyFolder) }
                }
            }
            return .finished(summary: L("Your cards were restored."))
        }
    }

    private func importDeck(_ takesProgress: Bool?, safetyFolder: URL) async throws -> Phase {
        let (service, url, scheduling, options) = (service, url, keepsProgress, keepsDeckOptions)
        let isMergeCopy = BackupLibrary.interruptedMerges.contains(url)
        if takesProgress == true {
            try await backendOffload {
                try readInPlace(url) { try service.takeDeckFileProgress($0.path, safetyFolder) }
            }
        } else if takesProgress == nil, scheduling, !isMergeCopy {
            let cards = try await backendOffload {
                try readInPlace(url) { try service.deckFileProgress($0.path) }
            }
            if cards > 0 { return .asking(cards: cards) }
        }
        let log = try await backendOffload {
            try readInPlace(url) {
                isMergeCopy
                    ? try service.importApkgForMerge($0.path)
                    : try service.importAnkiPackage($0.path, scheduling, options)
            }
        }
        return .finished(summary: L("\(log.newCount) added, \(log.updatedCount) updated, \(log.duplicateCount) already here"))
    }

    private func reportProgress() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            guard isRunning, !Task.isCancelled else { return }
            // Each stage of the import starts by clearing an earlier request,
            // so one that arrives between two stages has to be repeated.
            if isCancelling { try? service.abort() }
            if let detail = try? service.progress() { phase = .running(detail: detail) }
        }
    }

    /// Keeps the screen on, and asks for time to stop cleanly if the user
    /// leaves the app. Being suspended halfway through a write gets it killed.
    private func keepAwake() -> () -> Void {
        #if canImport(UIKit)
        let app = UIApplication.shared
        app.isIdleTimerDisabled = true
        let task = app.beginBackgroundTask(withName: "AmgiImport") { [weak self] in
            self?.ranOutOfBackgroundTime = true
            self?.cancel()
        }
        return {
            app.isIdleTimerDisabled = false
            app.endBackgroundTask(task)
        }
        #else
        return {}
        #endif
    }
}

/// Reads a file another app may own. The coordinator first downloads it when
/// it is still in iCloud Drive.
private func readInPlace<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
    var coordinationError: NSError?
    var result: Result<T, any Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { url in
        result = Result { try body(url) }
    }
    if let coordinationError { throw coordinationError }
    guard let result else { throw CocoaError(.fileReadUnknown) }
    return try result.get()
}
