import AnkiBackend
import AnkiKit
import AnkiServices
import AnkiSync
import Dependencies
import Foundation
import Synchronization

/// Syncs with Anki on the Mac: first the cards, then images and sounds in the
/// background.
final class MacSync: Sendable {
    static let shared = MacSync()

    private enum Media {
        case idle
        case running(Task<Void, Never>, done: Int, total: Int)
        case failed(any Error)
    }
    private let media = Mutex(Media.idle)

    func sync(with saved: MacPairing) async throws {
        @Dependency(\.ankiBackend) var backend
        @Dependency(\.importExportService) var importExport

        await stopMedia()
        Self.removeTemporaryFiles()
        guard let paths = backend.collectionPaths else { throw SyncError(message: "No collection is open.") }
        var pairing = saved
        if let address = await MacBrowser.address(of: saved.name) {
            (pairing.host, pairing.port) = address
            if pairing != saved { try? KeychainHelper.saveMac(pairing) }
        }
        let connection = MacConnection(pairing)
        do {
            try await exchangeCards(over: connection, importExport)
        } catch {
            connection.close()
            throw Self.explained(error, mac: saved.name)
        }
        startMedia(MacMediaExchange(
            connection: connection,
            folder: URL(fileURLWithPath: paths.mediaFolder),
            record: URL(fileURLWithPath: paths.collection).deletingLastPathComponent().appendingPathComponent("media-synced.json"),
            phoneID: saved.phoneID
        ), mac: saved.name)
    }

    private func exchangeCards(over connection: MacConnection, _ service: ImportExportService) async throws {
        // Studying can go on meanwhile. Another round then adds what came in between.
        for _ in 0..<3 {
            try Task.checkCancellation()
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("mac-sync-\(UUID().uuidString).anki2")
            defer { Self.removeTemporaryFiles() }
            let version = try await backendOffload { try service.copyCollection(copy) }
            try await connection.exchange(collection: copy)
            try Task.checkCancellation()
            if try await backendOffload({ try service.replaceCollection(copy, version) }) { return }
        }
        throw SyncError(message: "The cards kept changing during the sync. Try again.")
    }

    /// SQLite leaves files next to a copy, and a sync that iOS killed leaves all of its own.
    private static func removeTemporaryFiles() {
        let folder = FileManager.default.temporaryDirectory
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        for file in files ?? [] {
            let name = file.lastPathComponent
            // The system names downloads. A recent one may belong to something else that still runs.
            let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let isOldDownload = name.hasPrefix("CFNetworkDownload_") && changed.map { $0.timeIntervalSinceNow < -86400 } == true
            if name.hasPrefix("mac-sync-") || name.hasPrefix("mac-media-") || isOldDownload {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    // MARK: - Media

    /// Throws once what stopped the media exchange.
    func mediaStatus() throws -> MediaSyncStatus {
        try media.withLock { state in
            switch state {
            case .idle:
                return MediaSyncStatus(active: false, progress: nil)
            case .running(_, let done, let total):
                return MediaSyncStatus(active: true, progress: total == 0 ? nil : MediaSyncProgress(
                    checked: "\(done.formatted()) / \(total.formatted())", added: "", removed: "",
                    fraction: Double(done) / Double(total)
                ))
            case .failed(let error):
                state = .idle
                throw error
            }
        }
    }

    func stopMedia() async {
        guard case .running(let task, _, _) = media.withLock({ $0 }) else { return }
        task.cancel()
        await task.value
        media.withLock { $0 = .idle }
    }

    private func startMedia(_ exchange: MacMediaExchange, mac: String) {
        media.withLock { state in
            let task = Task.detached { [self] in
                let result: Media
                do {
                    try await exchange.run { done, total in
                        self.media.withLock {
                            if case .running(let task, _, _) = $0 { $0 = .running(task, done: done, total: total) }
                        }
                    }
                    result = .idle
                } catch {
                    result = .failed(Self.explained(error, mac: mac))
                }
                exchange.connection.close()
                media.withLock { $0 = result }
            }
            state = .running(task, done: 0, total: 0)
        }
    }

    // MARK: - Errors

    private static func explained(_ error: any Error, mac: String) -> any Error {
        switch error {
        case let refusal as MacConnection.Refusal where refusal.reason == "not_paired": SyncError.authFailed
        case let refusal as MacConnection.Refusal: SyncError(message: refusal.message)
        case let error as URLError where error.code != .cancelled:
            SyncError(message: "Can't reach Anki on \(mac). Open Anki there and check that both devices use the same Wi-Fi.")
        case is URLError: CancellationError()
        default: error
        }
    }
}
