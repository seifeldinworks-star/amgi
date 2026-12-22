import AnkiBackend
import AnkiKit
import AnkiProtoBridge
import AnkiClients
import Dependencies
import Foundation
import SQLite3
import Testing

@Suite struct ImportExportClientTests {
    @Test func importKeepsReviewsOnlyWhenAsked() async throws {
        try await withScratchCollection("import-source") { source, dir in
            try await addNote("alpha", to: source)
            let path = dir.appendingPathComponent("reviewed.apkg").path
            try await withDependencies { $0.ankiBackend = source } operation: {
                let scheduler = SchedulerClient.liveValue
                let queue = try await scheduler.getQueuedCards(1)
                let head = try #require(queue.cards.first)
                try await scheduler.answerReviewCard(head.card.id, .easy, 500, head.states)
                try await ImportExportClient.liveValue.exportApkgForMerge(path)
            }

            for keeps in [true, false] {
                try await withScratchCollection("import-target") { target, _ in
                    let log = try await withDependencies { $0.ankiBackend = target } operation: {
                        try await ImportExportClient.liveValue.importAnkiPackage(path, keeps, keeps)
                    }
                    #expect(log.newCount == 1)
                    let reviewed = try await target.invoke(.searchNoteIds(query: "-is:new"))
                    #expect(reviewed.count == (keeps ? 1 : 0))
                }
            }
        }
    }

    @Test func takingProgressFromADeckFileKeepsACopyOfTheCardsBefore() async throws {
        try await withScratchCollection("take-progress") { backend, dir in
            let safety = dir.appendingPathComponent("Backups")
            let deck = dir.appendingPathComponent("studied.apkg").path
            let unstudied = dir.appendingPathComponent("before.colpkg").path
            try FileManager.default.createDirectory(
                at: dir.appendingPathComponent("media"), withIntermediateDirectories: true
            )
            try await addNote("alpha", to: backend)
            try await use(backend) { try await $0.exportCollectionPackage(unstudied, false) }
            try await withDependencies { $0.ankiBackend = backend } operation: {
                let queue = try await SchedulerClient.liveValue.getQueuedCards(1)
                let head = try #require(queue.cards.first)
                try await SchedulerClient.liveValue.answerReviewCard(head.card.id, .easy, 500, head.states)
            }
            try await use(backend) { try await $0.exportApkgForMerge(deck) }
            try await use(backend) { try await $0.restoreCollection(unstudied, safety) }
            try #require(try await count("-is:new", in: backend) == 0)

            #expect(try await use(backend) { try await $0.deckFileProgress(deck) } == 1)
            try await use(backend) { try await $0.takeDeckFileProgress(deck, safety) }
            #expect(try await count("-is:new", in: backend) == 1)

            let copy = try #require(try contents(of: safety).first { $0.lastPathComponent.hasSuffix("before import.colpkg") })
            try await use(backend) { try await $0.restoreCollection(copy.path, safety) }
            #expect(try await count("-is:new", in: backend) == 0)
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
            try await use(backend) { try await $0.exportCollectionPackage(backup, true) }
            try await addNote("beta", to: backend)

            try await use(backend) { try await $0.restoreCollection(backup, safety) }
            #expect(try await count("alpha", in: backend) == 1)
            #expect(try await count("beta", in: backend) == 0)

            let copy = try #require(try contents(of: safety).first { $0.pathExtension == "colpkg" })
            try await use(backend) { try await $0.restoreCollection(copy.path, safety) }
            #expect(try await count("beta", in: backend) == 1)
        }
    }

    @Test func replacingTheCollectionStopsWhenItChangedMeanwhile() async throws {
        try await withScratchCollection("replace") { backend, dir in
            let (first, second) = (dir.appendingPathComponent("first.anki2"), dir.appendingPathComponent("second.anki2"))
            try await addNote("alpha", to: backend)
            let old = try await use(backend) { try await $0.copyCollection(first) }
            try await addNote("beta", to: backend)

            #expect(try await use(backend) { try await $0.replaceCollection(first, old) } == false)
            #expect(try await count("beta", in: backend) == 1)

            let current = try await use(backend) { try await $0.copyCollection(second) }
            #expect(try await use(backend) { try await $0.replaceCollection(first, current) })
            #expect(try await count("alpha", in: backend) == 1)
            #expect(try await count("beta", in: backend) == 0)
        }
    }

    @Test func callsDuringTheSwapWaitInsteadOfFailing() async throws {
        try await withScratchCollection("replace-busy") { backend, dir in
            try await addNote("alpha", to: backend)
            let copies = Task.detached {
                for index in 0..<20 {
                    _ = try await withDependencies { $0.ankiBackend = backend } operation: {
                        try await ImportExportClient.liveValue.copyCollection(dir.appendingPathComponent("\(index).anki2"))
                    }
                }
            }
            for _ in 0..<500 { #expect(try await count("alpha", in: backend) == 1) }
            try await copies.value
        }
    }

    @Test func fileThatDoesNotOpenLeavesTheOldCollection() async throws {
        try await withScratchCollection("replace-bad") { backend, dir in
            try await addNote("alpha", to: backend)
            let copy = dir.appendingPathComponent("copy.anki2")
            let version = try await use(backend) { try await $0.copyCollection(copy) }
            let junk = dir.appendingPathComponent("junk.anki2")
            try Data("junk".utf8).write(to: junk)
            await #expect(throws: (any Error).self) { try await use(backend) { try await $0.replaceCollection(junk, version) } }

            // Reads as a collection, but from an Anki of the future.
            var db: OpaquePointer?
            sqlite3_open(copy.path, &db)
            sqlite3_exec(db, "update col set ver = 99", nil, nil, nil)
            sqlite3_close(db)
            await #expect(throws: (any Error).self) { try await use(backend) { try await $0.replaceCollection(copy, version) } }
            #expect(try await count("alpha", in: backend) == 1)
        }
    }

    @Test func failedRestoreLeavesTheOldCollectionOpen() async throws {
        try await withScratchCollection("restore-bad") { backend, dir in
            try await addNote("alpha", to: backend)
            let bad = dir.appendingPathComponent("bad.colpkg")
            try Data("not a zip".utf8).write(to: bad)
            await #expect(throws: BackendError.self) {
                try await use(backend) { try await $0.restoreCollection(bad.path, dir.appendingPathComponent("Backups")) }
            }
            #expect(try await count("alpha", in: backend) == 1)
        }
    }

    @Test func restoreRepairsACollectionThatDoesNotOpen() async throws {
        try await withScratchCollection("restore-damaged") { source, dir in
            try await addNote("alpha", to: source)
            let backup = dir.appendingPathComponent("backup.colpkg").path
            let safety = dir.appendingPathComponent("Backups")
            try await use(source) { try await $0.exportCollectionPackage(backup, false) }

            let folder = dir.appendingPathComponent("damaged")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let damaged = folder.appendingPathComponent("collection.anki2")
            let junk = Data(repeating: 7, count: 8192)
            try junk.write(to: damaged)
            try junk.write(to: URL(fileURLWithPath: damaged.path + "-wal"))
            let backend = try AnkiBackend()
            defer { try? backend.closeCollection() }
            #expect(throws: (any Error).self) { try backend.openCollection(in: folder) }

            try await use(backend) { try await $0.restoreCollection(backup, safety) }
            #expect(try await count("alpha", in: backend) == 1)
            let copy = try #require(try contents(of: safety).first { $0.pathExtension == "anki2" })
            #expect(try Data(contentsOf: copy) == junk)
        }
    }

    /// `liveValue` is shared, so it only sees this backend while the call runs.
    private func use<T>(_ backend: AnkiBackend, _ body: (ImportExportClient) async throws -> T) async throws -> T {
        try await withDependencies { $0.ankiBackend = backend } operation: { try await body(.liveValue) }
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
