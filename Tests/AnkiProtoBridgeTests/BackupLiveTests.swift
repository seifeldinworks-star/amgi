import Foundation
import Testing
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend

@Suite struct BackupLiveTests {
    @Test func aBackupBringsTheCardsBack() throws {
        try withScratchCollection("backup") { backend, dir in
            let folder = try backupFolder(in: dir)
            try addNote("kept", to: backend)
            #expect(try backend.invoke(.createBackup(folder: folder.path)))
            try backend.invoke(.awaitBackupCompletion)
            let backup = try #require(try files(in: folder).first)
            #expect(backup.lastPathComponent.hasPrefix("backup-"))
            #expect(try backend.invoke(.createBackup(folder: folder.path)) == false, "nothing changed since")

            try addNote("later", to: backend)
            try backend.reopening { paths in
                try backend.closeCollection()
                try backend.invoke(.importCollectionPackage(path: backup.path, into: paths))
            }
            #expect(try backend.invoke(.searchNoteIds(query: "kept")).count == 1)
            #expect(try backend.invoke(.searchNoteIds(query: "later")).isEmpty)
        }
    }

    @Test func aBackupThatCannotBeWrittenIsReported() throws {
        try withScratchCollection("backup-fails") { backend, dir in
            try addNote("kept", to: backend)
            #expect(try backend.invoke(.createBackup(folder: dir.appendingPathComponent("missing").path)))
            #expect(throws: BackendError.self) { try backend.invoke(.awaitBackupCompletion) }
            #expect(try backend.invoke(.searchNoteIds(query: "kept")).count == 1)
        }
    }

    @Test func onlyOldAutomaticBackupsBeyondTheLimitsAreDeleted() throws {
        try withScratchCollection("backup-limits") { backend, dir in
            let folder = try backupFolder(in: dir)
            var limits = try backend.invoke(.backupLimits)
            #expect(limits == BackupLimits(daily: 12, weekly: 10, monthly: 9, minimumIntervalMinutes: 30))
            limits.daily = 2
            limits.weekly = 0
            limits.monthly = 0
            try backend.invoke(.setBackupLimits(limits))
            #expect(try backend.invoke(.backupLimits) == limits)
            // The other groups of preferences are left alone.
            #expect(try backend.invoke(.graphs(search: "", days: 1)).rolloverHour == 4)

            for name in ["backup-2025-01-01-10.00.00", "backup-2025-01-02-10.00.00", "backup-2025-01-03-10.00.00", "mine"] {
                try Data([1]).write(to: folder.appendingPathComponent(name + ".colpkg"))
            }
            #expect(try backend.invoke(.createBackup(folder: folder.path)))
            try backend.invoke(.awaitBackupCompletion)
            let left = try files(in: folder).map(\.lastPathComponent)
            #expect(left.count == 4, "\(left)")
            #expect(!left.contains("backup-2025-01-01-10.00.00.colpkg"))
            #expect(left.contains("mine.colpkg"))
        }
    }

    private func backupFolder(in dir: URL) throws -> URL {
        let folder = dir.appendingPathComponent("Automatic")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func files(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    }

    private func addNote(_ front: String, to backend: AnkiBackend) throws {
        let basic = try #require(try backend.invoke(.notetypeNames).first { $0.name == "Basic" })
        var note = try backend.invoke(.newNote(notetypeId: basic.id))
        note.fields = [front, "back"]
        try backend.invoke(.addNote(template: note, deckId: DeckID(1)))
    }
}
