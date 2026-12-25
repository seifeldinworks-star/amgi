//
//  RwkvEngineTests.swift
//  AnkiClientsTests
//

import AnkiBackend
@testable import AnkiClients
import AnkiProtoBridge
import ConcurrencyExtras
import Dependencies
import Foundation
import Testing

@Suite struct RwkvEngineTests {
    @Test func aCollectionThatIsClosedForAMomentIsTriedAgain() async throws {
        try await withScratchCollection("rwkv-retry") { backend, folder in
            let memories = LockIsolated<[String]>([])
            _ = try await RwkvEngine(backend: backend).run { memory in
                memories.withValue { $0.append(memory) }
                if memories.value.count == 1 { try? backend.closeCollection() } else { try? backend.openCollection(in: folder) }
                return .studyPace
            }
            let expected = folder.appendingPathComponent("rwkv-memory.bin").path
            #expect(memories.value == [expected, expected])
            await #expect(throws: BackendError.self) {
                try await RwkvEngine(backend: backend).run { .startRwkv(weights: "/none", memory: $0) }
            }
        }
    }

    @Test func whatItRemembersStaysOutOfBackupsAndGoesWithTheWeights() async throws {
        try await withScratchCollection("rwkv-file") { backend, folder in
            var file = folder.appendingPathComponent("rwkv-memory.bin")
            try Data([1]).write(to: file)
            _ = try await RwkvEngine(backend: backend).run { _ in .studyPace }
            file.removeAllCachedResourceValues()
            #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

            try await withDependencies {
                $0.ankiBackend = backend
                $0.rwkvWeightsClient.file = { nil }
            } operation: {
                try await SchedulerClient.liveValue.prepareDates()
            }
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }
    }
}
