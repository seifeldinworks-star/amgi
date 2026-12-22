import AnkiClients
import Dependencies
import Foundation
import Testing
@testable import AppShared

@Suite struct BackupLibraryTests {
    @Test func backupsAreMadeListedNewestFirstAndDeleted() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("backups-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = BackupLibrary(folder: folder, extensions: ["colpkg", "anki2"])
        let service = withDependencies {
            $0.importExportClient.exportCollectionPackage = { path, includeMedia in
                #expect(includeMedia)
                try Data([1]).write(to: URL(fileURLWithPath: path))
            }
        } operation: {
            @Dependency(\.importExportClient) var service
            return service
        }
        let first = try await library.create(with: service)
        try FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: first.path)
        // The name is the time, in milliseconds.
        try await Task.sleep(for: .milliseconds(2))
        let second = try await library.create(with: service)
        try Data([1]).write(to: folder.appendingPathComponent("notes.txt"))

        let entries = library.entries()
        #expect(entries.map(\.url.lastPathComponent) == [second, first].map(\.lastPathComponent))
        #expect(!entries.contains { !$0.canRestore })

        try library.delete(entries[0])
        #expect(library.entries().map(\.url.lastPathComponent) == [first.lastPathComponent])
        #expect(throws: (any Error).self) { try library.delete(entries[0]) }
    }
}
