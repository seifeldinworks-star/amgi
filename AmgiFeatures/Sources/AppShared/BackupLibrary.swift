import AnkiBackend
import AnkiClients
package import AnkiServices
package import Foundation

/// Backup files kept on this device, newest first.
package struct BackupLibrary {
    package struct Entry: Identifiable, Equatable {
        package let url: URL
        package let formattedDate: String
        package let fileSize: String
        let date: Date

        package var id: URL { url }
        /// Plain `.anki2` copies can be shared, but the engine only restores packages.
        package var canRestore: Bool { PackageKind(url) != nil }
    }

    package let folder: URL
    let extensions: Set<String>

    package static func backups(profileName: String) -> Self {
        Self(
            folder: .documentsDirectory.appendingPathComponent("Backups for \(profileName)", isDirectory: true),
            extensions: ["colpkg", "anki2"]
        )
    }

    /// Copies a failed sync merge leaves behind.
    package static var interruptedMerges: Self {
        Self(
            folder: SyncClient.mergeBackupsFolder,
            extensions: ["apkg"]
        )
    }

    func contains(_ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
    }

    /// Saves the open collection with its media, and returns the new file.
    package func create(with service: ImportExportService) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(ImportExportService.backupStamp()).colpkg")
        // A copy of the open collection file would miss its latest changes.
        try await backendOffload { try service.exportCollectionPackage(file.path, true) }
        return file
    }

    package func delete(_ entry: Entry) throws {
        try FileManager.default.removeItem(at: entry.url)
    }

    package func entries() -> [Entry] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        return files
            .filter { extensions.contains($0.pathExtension) }
            .map { url in
                let values = try? url.resourceValues(forKeys: keys)
                let date = values?.contentModificationDate ?? .distantPast
                return Entry(
                    url: url,
                    formattedDate: date.formatted(date: .abbreviated, time: .shortened),
                    fileSize: Int64(values?.fileSize ?? 0).formatted(.byteCount(style: .file)),
                    date: date
                )
            }
            .sorted { $0.date > $1.date }
    }
}

/// What an Anki file holds, by its extension.
package enum PackageKind {
    case deck
    case collection

    package init?(_ url: URL) {
        switch url.pathExtension.lowercased() {
        case "apkg": self = .deck
        case "colpkg": self = .collection
        default: return nil
        }
    }
}
