package import AnkiClients
package import Foundation

/// Backup files kept on this device, newest first.
package struct BackupLibrary {
    package struct Entry: Identifiable, Equatable {
        package let url: URL
        package let formattedDate: String
        let bytes: Int64
        let date: Date

        package var id: URL { url }
        package var fileSize: String { bytes.formatted(.byteCount(style: .file)) }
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

    /// Made by the app itself. They have their own folder, because the engine
    /// deletes old ones from it.
    package static func automatic(profileName: String) -> Self {
        Self(
            folder: backups(profileName: profileName).folder.appendingPathComponent("Automatic", isDirectory: true),
            extensions: ["colpkg"]
        )
    }

    /// Everything the cards of a profile can be restored from, newest first.
    package static func restorable(profileName: String) -> [Entry] {
        [backups(profileName: profileName), automatic(profileName: profileName)]
            .flatMap { $0.entries() }
            .filter(\.canRestore)
            .sorted { $0.date > $1.date }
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
    package func create(with client: ImportExportClient) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(ImportExportClient.backupStamp()).colpkg")
        // A copy of the open collection file would miss its latest changes.
        try await client.exportCollectionPackage(file.path, true)
        return file
    }

    /// Makes the folder, and removes a backup that was cut off because iOS
    /// closed the app while it was written.
    func prepareForAutomaticBackups() throws {
        var folder = self.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The cards themselves are already part of the iPhone's own backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        for entry in entries() where Self.isCutOff(entry.url) { try delete(entry) }
    }

    /// A zip file ends with a record of 22 bytes that starts with "PK\u{5}\u{6}".
    /// A file that cannot be read counts as whole, so it is never deleted.
    static func isCutOff(_ url: URL) -> Bool {
        let endRecord = Data([0x50, 0x4B, 0x05, 0x06])
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return false }
        guard size >= 22 else { return true }
        guard (try? file.seek(toOffset: size - 22)) != nil,
              let end = try? file.read(upToCount: endRecord.count)
        else { return false }
        return end != endRecord
    }

    package static func totalSize(of entries: [Entry]) -> String {
        entries.reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file))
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
                    bytes: Int64(values?.fileSize ?? 0),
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
