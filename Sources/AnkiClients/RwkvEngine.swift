//
//  RwkvEngine.swift
//  AnkiClients
//

import AnkiBackend
import Foundation

/// RWKV on the open collection. The first time it goes through all answers,
/// which takes seconds, so it works beside all other requests.
struct RwkvEngine {
    let backend: AnkiBackend

    /// Runs a request that gets the engine ready first.
    @concurrent
    func run<R: Sendable>(_ request: @Sendable (_ memory: String) -> Request<R>) async throws -> R {
        // Without a collection the request fails by itself.
        @Sendable func run() throws -> R { try backend.invoke(request(memory?.path ?? "")) }
        let result: R
        do {
            result = try run()
        } catch {
            // A sync may have closed the collection for a moment.
            result = try backend.exclusively(run)
        }
        // It can be made again, so it needs no place in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var file = memory
        try? file?.setResourceValues(values)
        return result
    }

    func forget() {
        if let memory { try? FileManager.default.removeItem(at: memory) }
    }

    /// What it remembers between two starts, beside the collection.
    /// `CollectionFiles` removes it together with that.
    private var memory: URL? {
        (backend.collectionPaths?.collection).map {
            URL(filePath: $0).deletingLastPathComponent().appending(path: "rwkv-memory.bin")
        }
    }
}
