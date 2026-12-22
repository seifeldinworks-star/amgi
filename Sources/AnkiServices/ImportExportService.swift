//
//  ImportExportService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros
public import Foundation

@DependencyClient
public struct ImportExportService: Sendable {
    public var importAnkiPackage: @Sendable (
        _ path: String, _ withScheduling: Bool, _ withDeckConfigs: Bool
    ) throws -> ImportLogSummary

    /// Replaces the open collection with the .colpkg at `path`, then opens the
    /// result. The current cards are first kept in `safetyFolder`: as a .colpkg
    /// when the collection is open, as a plain file copy when it is damaged.
    /// Media files are only added, never removed.
    public var restoreCollection: @Sendable (_ path: String, _ safetyFolder: URL) throws -> Void

    /// What the running import or export is doing. Nil when there is nothing to report.
    public var progress: @Sendable () throws -> String?
    /// Asks the running import or export to stop.
    public var abort: @Sendable () throws -> Void

    public var exportCollectionPackage: @Sendable (_ outPath: String, _ includeMedia: Bool) throws -> Void
    public var exportDeckPackage: @Sendable (
        _ deckId: DeckID,
        _ outPath: String,
        _ withScheduling: Bool,
        _ withDeckConfigs: Bool,
        _ withMedia: Bool,
        _ legacy: Bool
    ) throws -> UInt32

    /// Export the entire current collection as an .apkg suitable for the merge
    /// flow (re-importable into another collection). Always includes media,
    /// scheduling, and deck configs. A copy of the collection file goes next to
    /// it, because a package import cannot carry reviews over to cards that
    /// already exist.
    public var exportApkgForMerge: @Sendable (_ outPath: String) throws -> Void

    /// Import an .apkg into the current collection using merge-friendly
    /// options (merge notetypes, update notes/notetypes if newer), along with
    /// the reviews from the collection copy next to it.
    public var importApkgForMerge: @Sendable (_ path: String) throws -> ImportLogSummary

    /// Where `exportApkgForMerge` puts the collection copy for a package.
    public static func collectionCopy(forMergePackage path: String) -> String {
        ((path as NSString).deletingPathExtension as NSString).appendingPathExtension("anki2") ?? path + ".anki2"
    }
}

extension ImportExportService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            importAnkiPackage: { path, withScheduling, withDeckConfigs in
                try backend.invoke(.importAnkiPackage(
                    path: path, withScheduling: withScheduling, withDeckConfigs: withDeckConfigs
                ))
            },
            restoreCollection: { path, safetyFolder in
                guard let paths = backend.collectionPaths else {
                    throw BackendError(kind: .invalidInput, message: "No collection to replace")
                }
                let restored = Result {
                    try keepCurrentCollection(backend, paths, in: safetyFolder)
                    try backend.invoke(.importCollectionPackage(path: path, into: paths))
                    // A damaged collection can leave its journal behind, and
                    // SQLite would replay it into the restored file.
                    for suffix in ["-wal", "-shm"] {
                        try? FileManager.default.removeItem(atPath: paths.collection + suffix)
                    }
                }
                let reopened = Result { try backend.reopenCollection() }
                try restored.get()
                try reopened.get()
            },
            progress: { try backend.invoke(.packageProgress) },
            abort: { try backend.invoke(.requestAbort) },
            exportCollectionPackage: { outPath, includeMedia in
                let export = Result { try backend.invoke(.exportCollectionPackage(outPath: outPath, includeMedia: includeMedia)) }
                try backend.reopenCollection()
                try export.get()
            },
            exportDeckPackage: { deckId, outPath, withScheduling, withDeckConfigs, withMedia, legacy in
                try backend.invoke(.exportAnkiPackage(
                    deckId: deckId,
                    outPath: outPath,
                    withScheduling: withScheduling,
                    withDeckConfigs: withDeckConfigs,
                    withMedia: withMedia,
                    legacy: legacy
                ))
            },
            exportApkgForMerge: { outPath in
                try backend.invoke(.exportAnkiPackageForMerge(outPath: outPath))
                guard let paths = backend.collectionPaths else { return }
                try backend.closeCollection()
                let copied = Result {
                    try FileManager.default.copyItem(
                        atPath: paths.collection, toPath: Self.collectionCopy(forMergePackage: outPath)
                    )
                }
                try backend.reopenCollection()
                try copied.get()
            },
            importApkgForMerge: { path in
                let copy = Self.collectionCopy(forMergePackage: path)
                if FileManager.default.fileExists(atPath: copy) {
                    try backend.invoke(.mergeReviews(from: copy))
                }
                return try backend.invoke(.importAnkiPackageForMerge(path: path))
            }
        )
    }()
}

/// Leaves the collection closed, which the restore needs.
private func keepCurrentCollection(
    _ backend: AnkiBackend, _ paths: AnkiBackend.CollectionPaths, in folder: URL
) throws {
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    // Milliseconds: a second restore must not overwrite the copy it reads from.
    let stamp = Date.now.formatted(.verbatim(
        "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)_\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)-\(secondFraction: .fractional(3))",
        locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)
    ))
    let copy = folder.appendingPathComponent("\(stamp) before restore")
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

extension ImportExportService: TestDependencyKey {
    public static let testValue = ImportExportService()
}

extension DependencyValues {
    public var importExportService: ImportExportService {
        get { self[ImportExportService.self] }
        set { self[ImportExportService.self] = newValue }
    }
}
