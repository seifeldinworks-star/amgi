import AnkiClients
import AppCore
import ConcurrencyExtras
import Dependencies
import Foundation
import Sharing
import Testing
@testable import AppShared

/// The shortest file that ends like a zip file.
private let whole = Data([0x50, 0x4B, 0x05, 0x06]) + Data(repeating: 0, count: 18)

@MainActor
@Suite struct AutomaticBackupTests {
    private struct DiskFull: LocalizedError {
        var errorDescription: String? { "No space left" }
    }

    /// Runs `body` with a runner whose backups are files written by `write`.
    private func withRunner(
        interval: AutomaticBackupInterval = .daily,
        write: @escaping @Sendable (URL) throws -> Bool,
        _ body: (AutomaticBackup, BackupLibrary) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("automatic-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = BackupLibrary(folder: folder, extensions: ["colpkg"])
        try await withDependencies {
            $0.collectionClient.createBackup = { try write($0) }
        } operation: {
            @Shared(.automaticBackups) var saved
            $saved.withLock { $0 = interval }
            let runner = AutomaticBackup(lifecycle: CollectionLifecycle(profileID: { "test" }), library: { library })
            try await body(runner, library)
        }
    }

    @Test func onceADayIsEnough() async throws {
        try await withRunner(write: { folder in
            try whole.write(to: folder.appendingPathComponent("backup-\(UUID().uuidString).colpkg"))
            return true
        }) { runner, library in
            await runner.runIfDue()
            await runner.runIfDue()
            #expect(library.entries().count == 1)
            await runner.runIfDue(now: .now.addingTimeInterval(24 * 3600))
            #expect(library.entries().count == 2)
            #expect(runner.failure == nil)
        }
    }

    @Test func nothingIsWrittenWhileItIsOff() async throws {
        let calls = LockIsolated(0)
        try await withRunner(interval: .off, write: { _ in
            calls.withValue { $0 += 1 }
            return true
        }) { runner, _ in
            await runner.runIfDue()
            #expect(calls.value == 0)
        }
    }

    @Test func aFailedBackupIsReportedAndLeavesOnlyTheGoodOnes() async throws {
        let fails = LockIsolated(false)
        try await withRunner(write: { folder in
            try whole.write(to: folder.appendingPathComponent("backup-\(UUID().uuidString).colpkg"))
            if fails.value { throw DiskFull() }
            return true
        }) { runner, library in
            await runner.runIfDue()
            let good = library.entries()
            fails.setValue(true)
            let tomorrow = Date.now.addingTimeInterval(24 * 3600)
            await runner.runIfDue(now: tomorrow)
            #expect(library.entries() == good)
            #expect(runner.failure == "No space left")

            fails.setValue(false)
            await runner.runIfDue(now: tomorrow)
            #expect(runner.failure == nil)
            #expect(library.entries().count == 2)
        }
    }

    @Test func aBackupThatWasCutOffIsReplaced() async throws {
        try await withRunner(write: { folder in
            try whole.write(to: folder.appendingPathComponent("backup-new.colpkg"))
            return true
        }) { runner, library in
            try FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)
            // Written a moment ago, so it would count as today's backup.
            try Data(repeating: 7, count: 500).write(to: library.folder.appendingPathComponent("backup-cut.colpkg"))
            await runner.runIfDue()
            #expect(library.entries().map(\.url.lastPathComponent) == ["backup-new.colpkg"])
        }
    }

    @Test func studyingEarlierThanYesterdayStillCounts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Africa/Cairo"))
        func date(_ day: Int, _ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
        }
        let evening = try date(1, 23)
        #expect(AutomaticBackupInterval.daily.isDue(last: evening, now: try date(2, 7), calendar: calendar))
        #expect(!AutomaticBackupInterval.daily.isDue(last: try date(1, 1), now: evening, calendar: calendar))
        #expect(!AutomaticBackupInterval.weekly.isDue(last: evening, now: try date(7, 23), calendar: calendar))
        #expect(AutomaticBackupInterval.weekly.isDue(last: evening, now: try date(8, 7), calendar: calendar))
        #expect(AutomaticBackupInterval.hourly.isDue(last: try date(2, 7), now: try date(2, 8), calendar: calendar))
        #expect(!AutomaticBackupInterval.sixHourly.isDue(last: try date(2, 7), now: try date(2, 12), calendar: calendar))
        #expect(AutomaticBackupInterval.daily.isDue(last: nil, now: evening))
        #expect(!AutomaticBackupInterval.off.isDue(last: nil, now: evening))
    }
}
