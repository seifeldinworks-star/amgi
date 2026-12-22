import AnkiBackend
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import Synchronization
import Testing
@testable import AppShared

@MainActor
@Suite struct PackageImportTests {
    private let file = URL(fileURLWithPath: #filePath)

    @Test func importReadsThePickedFileInPlaceWithTheChosenOptions() async throws {
        let call = Mutex<(path: String, scheduling: Bool, options: Bool)?>(nil)
        let model = withDependencies {
            $0.importExportService.importAnkiPackage = { path, scheduling, options in
                call.withLock { $0 = (path, scheduling, options) }
                return ImportLogSummary(newCount: 3, updatedCount: 2, duplicateCount: 1)
            }
            $0.importExportService.deckFileProgress = { _ in 0 }
            $0.importExportService.progress = { nil }
        } operation: { PackageImportModel(url: file, kind: .deck) }
        model.keepsDeckOptions = false
        await model.run()

        let made = try #require(call.withLock { $0 })
        #expect(made.path == file.path)
        #expect(made.scheduling)
        #expect(!made.options)
        guard case .finished = model.phase else { Issue.record("\(model.phase)"); return }
    }

    @Test(arguments: [true, false])
    func progressForCardsThatAreHereMovesOnlyAfterAYes(answer: Bool) async throws {
        let calls = Mutex<[String]>([])
        let model = withDependencies {
            $0.importExportService.deckFileProgress = { _ in
                calls.withLock { $0.append("count") }
                return 7
            }
            $0.importExportService.takeDeckFileProgress = { _, _ in calls.withLock { $0.append("take") } }
            $0.importExportService.importAnkiPackage = { _, _, _ in
                calls.withLock { $0.append("import") }
                return ImportLogSummary(newCount: 0, updatedCount: 0, duplicateCount: 7)
            }
            $0.importExportService.progress = { nil }
        } operation: { PackageImportModel(url: file, kind: .deck) }
        await model.run()
        #expect(model.phase == .asking(cards: 7))
        #expect(calls.withLock { $0 } == ["count"])

        await model.run(takesProgress: answer)
        #expect(model.isFinished)
        #expect(calls.withLock { $0 } == (answer ? ["count", "take", "import"] : ["count", "import"]))
    }

    @Test func importingWithoutProgressDoesNotLookForAny() async throws {
        let model = withDependencies {
            $0.importExportService.deckFileProgress = { _ in
                Issue.record("the switch is off")
                return 7
            }
            $0.importExportService.importAnkiPackage = { _, _, _ in
                ImportLogSummary(newCount: 0, updatedCount: 0, duplicateCount: 7)
            }
            $0.importExportService.progress = { nil }
        } operation: { PackageImportModel(url: file, kind: .deck) }
        model.keepsProgress = false
        await model.run()
        #expect(model.isFinished)
    }

    @Test func cancellingReturnsToTheStartWithoutAnError() async throws {
        let aborted = Mutex(false)
        let model = withDependencies {
            $0.importExportService.importAnkiPackage = { _, _, _ in
                while !aborted.withLock({ $0 }) { Thread.sleep(forTimeInterval: 0.01) }
                throw BackendError(kind: .interrupted, message: "")
            }
            $0.importExportService.abort = { aborted.withLock { $0 = true } }
            $0.importExportService.deckFileProgress = { _ in 0 }
            $0.importExportService.progress = { nil }
        } operation: { PackageImportModel(url: file, kind: .deck) }
        let run = Task { await model.run() }
        while !model.isRunning { await Task.yield() }
        model.cancel()
        #expect(model.isCancelling)
        await run.value
        #expect(model.phase == .ready)
    }

    @Test func aFailedImportShowsWhy() async {
        let model = withDependencies {
            $0.importExportService.importAnkiPackage = { _, _, _ in
                throw BackendError(kind: .importError, message: "The file is damaged")
            }
            $0.importExportService.deckFileProgress = { _ in 0 }
            $0.importExportService.progress = { nil }
        } operation: { PackageImportModel(url: file, kind: .deck) }
        await model.run()
        #expect(model.phase == .failed("The file is damaged"))
    }

    @Test func replacingTheCollectionRefreshesTheAppOnlyWhenItWorked() async throws {
        struct Failure: Error {}
        let lifecycle = CollectionLifecycle(profileID: { "A" })
        lifecycle.markUnavailable()
        await #expect(throws: Failure.self) {
            try await CollectionTransition.replaceCollection(lifecycle: lifecycle, revokeSnapshots: {}) { throw Failure() }
        }
        #expect(lifecycle.current == nil)
        let shown = lifecycle.presentationID

        try await CollectionTransition.replaceCollection(lifecycle: lifecycle, revokeSnapshots: {}) {
            #expect(!lifecycle.beginTransition())
        }
        #expect(lifecycle.current != nil)
        #expect(lifecycle.presentationID == shown + 1)
    }

    @Test func leftoversOfAnOldImportGoAndEverythingElseStays() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("leftovers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let launch = Date.now.addingTimeInterval(60)
        for name in ["AnKing.apkg", "old.colpkg", ".tmpAb12", "collection.anki2", "media.db"] {
            try Data([1]).write(to: folder.appendingPathComponent(name))
        }
        let fresh = folder.appendingPathComponent(".tmpNew")
        try Data([1]).write(to: fresh)
        try FileManager.default.setAttributes([.modificationDate: launch.addingTimeInterval(1)], ofItemAtPath: fresh.path)

        ImportLeftovers.remove(in: folder, olderThan: launch)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(left) == [".tmpNew", "collection.anki2", "media.db"])
    }

    @Test func backupsListNewestFirstAndOnlyPackagesCanBeRestored() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("backups-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (index, name) in ["old.anki2", "new.colpkg", "notes.txt"].enumerated() {
            let url = folder.appendingPathComponent(name)
            try Data([1]).write(to: url)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: Double(index) * 1000)], ofItemAtPath: url.path
            )
        }
        let entries = BackupLibrary(folder: folder, extensions: ["colpkg", "anki2"]).entries()
        #expect(entries.map(\.url.lastPathComponent) == ["new.colpkg", "old.anki2"])
        #expect(entries.map(\.canRestore) == [true, false])
    }
}
