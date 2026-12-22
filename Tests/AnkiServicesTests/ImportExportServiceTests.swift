import AnkiBackend
import AnkiKit
import AnkiProtoBridge
import AnkiServices
import Dependencies
import Foundation
import Testing

@Suite struct ImportExportServiceTests {
    @Test func importKeepsReviewsOnlyWhenAsked() async throws {
        try await withScratchCollection("import-source") { source, dir in
            try await addNote("alpha", to: source)
            let path = dir.appendingPathComponent("reviewed.apkg").path
            try withDependencies { $0.ankiBackend = source } operation: {
                let scheduler = SchedulerService.liveValue
                let head = try #require(try scheduler.getQueuedCards(1).cards.first)
                try scheduler.answerReviewCard(head.card.id, .easy, 500, head.states)
                try ImportExportService.liveValue.exportApkgForMerge(path)
            }

            for keeps in [true, false] {
                try await withScratchCollection("import-target") { target, _ in
                    let log = try withDependencies { $0.ankiBackend = target } operation: {
                        try ImportExportService.liveValue.importAnkiPackage(path, keeps, keeps)
                    }
                    #expect(log.newCount == 1)
                    let reviewed = try await target.invoke(.searchNoteIds(query: "-is:new"))
                    #expect(reviewed.count == (keeps ? 1 : 0))
                }
            }
        }
    }

    @Test func restoreReplacesTheCollectionAndKeepsACopyOfTheOldOne() async throws {
        try await withScratchCollection("restore") { backend, dir in
            let backup = dir.appendingPathComponent("backup.colpkg").path
            let safety = dir.appendingPathComponent("Backups")
            try FileManager.default.createDirectory(
                at: dir.appendingPathComponent("media"), withIntermediateDirectories: true
            )
            try await addNote("alpha", to: backend)
            try use(backend) { try $0.exportCollectionPackage(backup, true) }
            try await addNote("beta", to: backend)

            try use(backend) { try $0.restoreCollection(backup, safety) }
            #expect(try await count("alpha", in: backend) == 1)
            #expect(try await count("beta", in: backend) == 0)

            let copy = try #require(try contents(of: safety).first { $0.pathExtension == "colpkg" })
            try use(backend) { try $0.restoreCollection(copy.path, safety) }
            #expect(try await count("beta", in: backend) == 1)
        }
    }

    @Test func failedRestoreLeavesTheOldCollectionOpen() async throws {
        try await withScratchCollection("restore-bad") { backend, dir in
            try await addNote("alpha", to: backend)
            let bad = dir.appendingPathComponent("bad.colpkg")
            try Data("not a zip".utf8).write(to: bad)
            #expect(throws: BackendError.self) {
                try use(backend) { try $0.restoreCollection(bad.path, dir.appendingPathComponent("Backups")) }
            }
            #expect(try await count("alpha", in: backend) == 1)
        }
    }

    @Test func restoreRepairsACollectionThatDoesNotOpen() async throws {
        try await withScratchCollection("restore-damaged") { source, dir in
            try await addNote("alpha", to: source)
            let backup = dir.appendingPathComponent("backup.colpkg").path
            let safety = dir.appendingPathComponent("Backups")
            try use(source) { try $0.exportCollectionPackage(backup, false) }

            let damaged = dir.appendingPathComponent("damaged.anki2")
            let junk = Data(repeating: 7, count: 8192)
            try junk.write(to: damaged)
            try junk.write(to: URL(fileURLWithPath: damaged.path + "-wal"))
            let backend = try AnkiBackend()
            defer { try? backend.closeCollection() }
            #expect(throws: (any Error).self) {
                try backend.openCollection(
                    collectionPath: damaged.path,
                    mediaFolderPath: dir.appendingPathComponent("media").path,
                    mediaDbPath: dir.appendingPathComponent("other.db").path
                )
            }

            try use(backend) { try $0.restoreCollection(backup, safety) }
            #expect(try await count("alpha", in: backend) == 1)
            let copy = try #require(try contents(of: safety).first { $0.pathExtension == "anki2" })
            #expect(try Data(contentsOf: copy) == junk)
        }
    }

    /// `liveValue` is shared, so it only sees this backend while the call runs.
    private func use(_ backend: AnkiBackend, _ body: (ImportExportService) throws -> Void) throws {
        try withDependencies { $0.ankiBackend = backend } operation: { try body(.liveValue) }
    }

    private func addNote(_ front: String, to backend: AnkiBackend) async throws {
        let basic = try #require(try await backend.invoke(.notetypeNames).first { $0.name == "Basic" })
        var note = try await backend.invoke(.newNote(notetypeId: basic.id))
        note.fields = [front, "Back"]
        try await backend.invoke(.addNote(template: note, deckId: DeckID(1)))
    }

    private func count(_ query: String, in backend: AnkiBackend) async throws -> Int {
        try await backend.invoke(.searchNoteIds(query: query)).count
    }

    private func contents(of folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    }
}
