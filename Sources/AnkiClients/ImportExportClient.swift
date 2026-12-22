//
//  ImportExportClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros
import SQLite3
public import Foundation

@DependencyClient
public struct ImportExportClient: Sendable {
    public var importAnkiPackage: @Sendable (
        _ path: String, _ withScheduling: Bool, _ withDeckConfigs: Bool
    ) async throws -> ImportLogSummary

    /// Returns how many cards here the .apkg at `path` has other progress for,
    /// which `importAnkiPackage` leaves alone.
    public var deckFileProgress: @Sendable (_ path: String) async throws -> Int
    /// Gives those cards the newest progress of both. The current cards are
    /// first kept in `safetyFolder` as a .colpkg.
    public var takeDeckFileProgress: @Sendable (_ path: String, _ safetyFolder: URL) async throws -> Void

    /// Replaces the open collection with the .colpkg at `path`, then opens the
    /// result. The current cards are first kept in `safetyFolder`: as a .colpkg
    /// when the collection is open, as a plain file copy when it is damaged.
    /// Media files are only added, never removed.
    public var restoreCollection: @Sendable (_ path: String, _ safetyFolder: URL) async throws -> Void

    /// Copies the collection file to `copy` and returns the version of the copy,
    /// which `replaceCollection` takes.
    public var copyCollection: @Sendable (_ copy: URL) async throws -> Int64

    /// Puts the collection file `file` in place of the current one, unless that
    /// is no longer at `version`. Returns whether it did. The old collection
    /// stays next to it, and returns if the new one does not open.
    public var replaceCollection: @Sendable (_ file: URL, _ version: Int64) async throws -> Bool

    /// What the running import or export is doing. Nil when there is nothing to report.
    public var progress: @Sendable () throws -> String?
    /// Asks the running import or export to stop. An import then throws `CancellationError`.
    public var abort: @Sendable () throws -> Void

    public var exportCollectionPackage: @Sendable (_ outPath: String, _ includeMedia: Bool) async throws -> Void
    public var exportDeckPackage: @Sendable (
        _ deckId: DeckID,
        _ outPath: String,
        _ withScheduling: Bool,
        _ withDeckConfigs: Bool,
        _ withMedia: Bool,
        _ legacy: Bool
    ) async throws -> UInt32

    /// Export the entire current collection as an .apkg suitable for the merge
    /// flow (re-importable into another collection). Always includes media,
    /// scheduling, and deck configs. A copy of the collection file goes next to
    /// it, because a package import cannot carry reviews over to cards that
    /// already exist.
    public var exportApkgForMerge: @Sendable (_ outPath: String) async throws -> Void

    /// Import an .apkg into the current collection using merge-friendly
    /// options (merge notetypes, update notes/notetypes if newer), along with
    /// the reviews from the collection copy next to it.
    public var importApkgForMerge: @Sendable (_ path: String) async throws -> ImportLogSummary

    /// Starts the name of a backup file. In milliseconds: a second restore must
    /// not overwrite the copy it reads from.
    public static func backupStamp() -> String {
        Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)_\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)-\(secondFraction: .fractional(3))",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)
        ))
    }

    /// Where `exportApkgForMerge` puts the collection copy for a package.
    public static func collectionCopy(forMergePackage path: String) -> String {
        ((path as NSString).deletingPathExtension as NSString).appendingPathExtension("anki2") ?? path + ".anki2"
    }
}

extension ImportExportClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            importAnkiPackage: { path, withScheduling, withDeckConfigs in
                try await stoppable {
                    try readInPlace(path) {
                        try backend.invoke(.importAnkiPackage(
                            path: $0, withScheduling: withScheduling, withDeckConfigs: withDeckConfigs
                        ))
                    }
                }
            },
            deckFileProgress: { path in
                try await stoppable {
                    try readInPlace(path) { try backend.invoke(.deckFileProgress(path: $0, take: false)) }
                }
            },
            takeDeckFileProgress: { path, safetyFolder in
                try await stoppable {
                    try readInPlace(path) { path in
                        try backend.reopening { try keepCurrentCollection(backend, $0, in: safetyFolder, before: "import") }
                        _ = try backend.invoke(.deckFileProgress(path: path, take: true))
                    }
                }
            },
            restoreCollection: { path, safetyFolder in
                try await stoppable {
                    try readInPlace(path) { path in
                        try backend.reopening { paths in
                            try keepCurrentCollection(backend, paths, in: safetyFolder, before: "restore")
                            try backend.invoke(.importCollectionPackage(path: path, into: paths))
                            // A damaged collection can leave its journal behind, and
                            // SQLite would replay it into the restored file.
                            for suffix in ["-wal", "-shm"] {
                                try? FileManager.default.removeItem(atPath: paths.collection + suffix)
                            }
                        }
                    }
                }
            },
            copyCollection: { copy in
                try await backendOffload {
                    try backend.reopening { paths in
                        try backend.closeCollection()
                        try FileManager.default.copyItem(at: URL(fileURLWithPath: paths.collection), to: copy)
                        return try collectionVersion(copy)
                    }
                }
            },
            replaceCollection: { file, version in
                try await backendOffload { try putInPlace(file, ifStillAt: version, backend) }
            },
            progress: { try backend.invoke(.packageProgress) },
            abort: { try backend.invoke(.requestAbort) },
            exportCollectionPackage: { outPath, includeMedia in
                try await backendOffload {
                    // The engine closes the collection for this.
                    try backend.reopening { _ in
                        try backend.invoke(.exportCollectionPackage(outPath: outPath, includeMedia: includeMedia))
                    }
                }
            },
            exportDeckPackage: { deckId, outPath, withScheduling, withDeckConfigs, withMedia, legacy in
                try await backend.invoke(.exportAnkiPackage(
                    deckId: deckId,
                    outPath: outPath,
                    withScheduling: withScheduling,
                    withDeckConfigs: withDeckConfigs,
                    withMedia: withMedia,
                    legacy: legacy
                ))
            },
            exportApkgForMerge: { outPath in
                try await backendOffload {
                    try backend.invoke(.exportAnkiPackageForMerge(outPath: outPath))
                    try backend.reopening { paths in
                        try backend.closeCollection()
                        try FileManager.default.copyItem(
                            atPath: paths.collection, toPath: Self.collectionCopy(forMergePackage: outPath)
                        )
                    }
                }
            },
            importApkgForMerge: { path in
                try await stoppable {
                    let copy = Self.collectionCopy(forMergePackage: path)
                    if FileManager.default.fileExists(atPath: copy) {
                        try backend.invoke(.mergeReviews(from: copy))
                    }
                    return try backend.invoke(.importAnkiPackageForMerge(path: path))
                }
            }
        )
    }()
}

/// Reads a file another app may own. The coordinator first downloads it when
/// it is still in iCloud Drive.
private func readInPlace<T>(_ path: String, _ body: (String) throws -> T) throws -> T {
    var coordinationError: NSError?
    var result: Result<T, any Error>?
    NSFileCoordinator().coordinate(
        readingItemAt: URL(fileURLWithPath: path), options: .withoutChanges, error: &coordinationError
    ) { url in
        result = Result { try body(url.path) }
    }
    if let coordinationError { throw coordinationError }
    guard let result else { throw CocoaError(.fileReadUnknown) }
    return try result.get()
}

private func putInPlace(_ file: URL, ifStillAt version: Int64, _ backend: AnkiBackend) throws -> Bool {
    // Throws when the file is not a collection.
    _ = try collectionVersion(file)
    let previous = try backend.reopening { paths -> URL? in
        try backend.closeCollection()
        let collection = URL(fileURLWithPath: paths.collection)
        guard try collectionVersion(collection) == version else { return nil }
        let previous = collection.deletingLastPathComponent().appendingPathComponent("collection.before-sync.anki2")
        try? FileManager.default.removeItem(at: previous)
        try FileManager.default.copyItem(at: collection, to: previous)
        // One step, so there is a whole collection at any moment.
        _ = try FileManager.default.replaceItemAt(collection, withItemAt: file)
        return previous
    } recover: { paths, previous in
        guard let previous else { return }
        let collection = URL(fileURLWithPath: paths.collection)
        try FileManager.default.removeItem(at: collection)
        try FileManager.default.copyItem(at: previous, to: collection)
    }
    return previous != nil
}

/// Anki counts this up with every change.
private func collectionVersion(_ file: URL) throws -> Int64 {
    var db: OpaquePointer?
    var statement: OpaquePointer?
    defer {
        sqlite3_finalize(statement)
        sqlite3_close(db)
    }
    guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
          sqlite3_prepare_v2(db, "select mod from col", -1, &statement, nil) == SQLITE_OK,
          sqlite3_step(statement) == SQLITE_ROW
    else { throw BackendError(kind: .dbError, message: "The file is not an Anki collection") }
    return sqlite3_column_int64(statement, 0)
}

/// Leaves the collection closed, which the restore needs.
private func keepCurrentCollection(
    _ backend: AnkiBackend, _ paths: AnkiBackend.CollectionPaths, in folder: URL, before step: String
) throws {
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    let copy = folder.appendingPathComponent("\(ImportExportClient.backupStamp()) before \(step)")
    if (try? backend.invoke(.hasUndoableAction)) != nil {
        try backend.invoke(.exportCollectionPackage(
            outPath: copy.appendingPathExtension("colpkg").path, includeMedia: false
        ))
        return
    }
    for suffix in ["", "-wal"] where fileManager.fileExists(atPath: paths.collection + suffix) {
        try fileManager.copyItem(
            atPath: paths.collection + suffix,
            toPath: copy.appendingPathExtension("anki2").path + suffix
        )
    }
}

extension ImportExportClient: TestDependencyKey {
    public static let testValue = ImportExportClient()
}

extension DependencyValues {
    public var importExportClient: ImportExportClient {
        get { self[ImportExportClient.self] }
        set { self[ImportExportClient.self] = newValue }
    }
}
