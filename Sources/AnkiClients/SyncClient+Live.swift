//
//  SyncClient+Live.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AnkiBackend
import AnkiKit
import AnkiSync
public import Dependencies
import DependenciesMacros
public import Foundation
import Logging

private let logger = Logger(label: "com.ankiapp.sync.client")

/// How long a merge-flow backup is kept before it's considered stale. A failed
/// merge deliberately leaves its backup on disk for recovery; this window is
/// generous enough to cover that while preventing indefinite accumulation.
private let mergeBackupRetention: TimeInterval = 7 * 24 * 60 * 60

/// Path for a merge-flow backup .apkg. Lives in Documents so it survives
/// across app launches if the merge fails partway.
private func makeMergeBackupURL(in folder: URL, now: Date) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    sweepStaleMergeBackups(in: folder, now: now)

    let stamp = Int(now.timeIntervalSince1970)
    return folder.appendingPathComponent("merge-backup-\(stamp)-\(UUID().uuidString).apkg")
}

/// Removes merge-backup files older than `mergeBackupRetention` so failed
/// merges don't pile up tens-of-MB files in the user's Documents. Best-effort:
/// any error sweeping a single file is logged and skipped.
private func sweepStaleMergeBackups(in folder: URL, now: Date) {
    let fileManager = FileManager.default
    let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
    guard let entries = try? fileManager.contentsOfDirectory(
        at: folder,
        includingPropertiesForKeys: Array(keys),
        options: [.skipsHiddenFiles]
    ) else { return }

    let cutoff = now.addingTimeInterval(-mergeBackupRetention)
    let prefix = "merge-backup-"
    for entry in entries
    where entry.lastPathComponent.hasPrefix(prefix) && ["apkg", "anki2"].contains(entry.pathExtension) {
        let name = entry.deletingPathExtension().lastPathComponent.dropFirst(prefix.count)
        let parts = name.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard let stamp = parts.first, let timestamp = Int(stamp), String(timestamp) == stamp,
              parts.count == 1 || UUID(uuidString: String(parts[1])) != nil,
              let values = try? entry.resourceValues(forKeys: keys),
              values.isRegularFile == true, values.isSymbolicLink == false,
              let modified = values.contentModificationDate, modified < cutoff else { continue }
        do {
            try fileManager.removeItem(at: entry)
            logger.info("Swept stale merge backup \(entry.lastPathComponent)")
        } catch {
            logger.warning("Failed to sweep stale merge backup \(entry.lastPathComponent): \(error.localizedDescription)")
        }
    }
}

extension SyncClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.syncService) var syncService
        @Dependency(\.importExportClient) var importExport

        return Self(
            account: { .saved() },
            signOut: { forgetAccount(forgettingServer: $0) },
            sync: {
                if let mac = KeychainHelper.loadMac() {
                    logger.info("Starting sync with the Mac")
                    return try await MacSync.shared.sync(with: mac)
                }
                let (endpoint, hostKey) = try credentials()
                logger.info("Starting sync")
                try await syncService.sync(endpoint, hostKey)
            },
            fullSync: { direction, safetyFolder in
                let (endpoint, hostKey) = try credentials()
                try await syncService.fullSync(endpoint, hostKey, direction, true, safetyFolder)
            },
            progress: { KeychainHelper.loadMac() == nil ? try syncService.progress() : nil },
            mediaSyncStatus: {
                KeychainHelper.loadMac() == nil ? try await syncService.mediaSyncStatus() : try MacSync.shared.mediaStatus()
            },
            abortMediaSync: {
                await MacSync.shared.stopMedia()
                try await syncService.abortMediaSync()
            },
            abortSync: { try await syncService.abortSync() },
            merge: { progress in
                let (endpoint, hostKey) = try credentials()

                try await runMerge(
                    in: mergeBackupsFolder,
                    progress: progress,
                    exportBackup: { path in
                        try await importExport.exportApkgForMerge(path)
                    },
                    fullSync: { direction, media in
                        // `exportBackup` already made the copy.
                        try await syncService.fullSync(endpoint, hostKey, direction, media, nil)
                    },
                    importBackup: { path in
                        _ = try await importExport.importApkgForMerge(path)
                    }
                )
            }
        )
    }()

    /// Holds the copy a merge starts from. It stays when the merge fails.
    public static var mergeBackupsFolder: URL {
        .documentsDirectory.appendingPathComponent("MergeBackups", isDirectory: true)
    }

    static func runMerge(
        in folder: URL,
        now: Date = Date(),
        progress: @Sendable (MergeStep) -> Void = { _ in },
        exportBackup: (String) async throws -> Void,
        fullSync: (SyncDirection, Bool) async throws -> Void,
        importBackup: (String) async throws -> Void
    ) async throws {
        try Task.checkCancellation()
        let backupURL = try makeMergeBackupURL(in: folder, now: now)
        let backupPath = backupURL.path

        progress(.backup)
        logger.info("Merge: exporting local backup to \(backupPath)")
        do {
            try await exportBackup(backupPath)
        } catch {
            removeMergeBackup(at: backupURL)
            throw SyncError.mergeFailed(.backup, reason: error.localizedDescription, backupPath: nil)
        }

        func run(_ step: MergeStep, _ work: () async throws -> Void) async throws {
            progress(step)
            do {
                try Task.checkCancellation()
                try await work()
                try Task.checkCancellation()
            } catch {
                logger.error("Merge failed at \(step): \(error.localizedDescription)")
                throw SyncError.mergeFailed(step, reason: error.localizedDescription, backupPath: backupPath)
            }
        }

        try await run(.download) { try await fullSync(.download, false) }
        try await run(.combine) { try await importBackup(backupPath) }
        try await run(.upload) { try await fullSync(.upload, true) }

        removeMergeBackup(at: backupURL)
        logger.info("Merge complete")
    }

    private static func removeMergeBackup(at url: URL) {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(atPath: ImportExportClient.collectionCopy(forMergePackage: url.path))
    }
}
