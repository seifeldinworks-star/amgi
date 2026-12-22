import Foundation
import Reader
import Synchronization
import Testing
@testable import ReaderDictionary

@Suite struct DictionaryLibraryTests {
    typealias Entry = AppDictionaryConfig.Entry

    private func withRuntime(
        remote: AppDictionaryConfig? = nil,
        _ body: (DictionaryLookupRuntime, _ folder: URL, _ synced: () -> AppDictionaryConfig?) async throws -> Void
    ) async throws {
        struct Synced: Codable { var updatedAt: Date; var config: AppDictionaryConfig }
        let profileID = "library-test-" + UUID().uuidString
        let folder = URL.applicationSupportDirectory.appendingPathComponent("ReaderDictionaries/\(profileID)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let stored = Mutex<Data?>(try remote.map { try JSONEncoder().encode(Synced(updatedAt: .now, config: $0)) })
        let store = DictionaryConfigStore(
            load: { _ in stored.withLock { $0 } },
            save: { data, _ in stored.withLock { $0 = data } }
        )
        try await body(DictionaryLookupRuntime(configStore: store, profileID: profileID), folder) {
            stored.withLock { $0 }.flatMap { try? JSONDecoder().decode(Synced.self, from: $0).config }
        }
    }

    private var fixture: URL {
        get throws {
            try #require(Bundle.module.url(forResource: "scan-length", withExtension: "zip", subdirectory: "Fixtures"))
        }
    }

    /// A zip with one uncompressed `index.json`.
    private func archive(title: String) throws -> URL {
        let json = try JSONSerialization.data(withJSONObject: ["title": title, "format": 3, "revision": "1"])
        let name = Data("index.json".utf8)
        func bytes(_ value: Int, _ count: Int) -> Data { Data((0..<count).map { UInt8(value >> (8 * $0) & 255) }) }
        let sizes = bytes(0, 4) + bytes(json.count, 4) + bytes(json.count, 4) + bytes(name.count, 2) + bytes(0, 2)
        let local = Data([0x50, 0x4b, 3, 4]) + bytes(20, 2) + bytes(0, 8) + sizes + name + json
        let central = Data([0x50, 0x4b, 1, 2]) + bytes(20, 2) + bytes(20, 2) + bytes(0, 8) + sizes + bytes(0, 14) + name
        let end = Data([0x50, 0x4b, 5, 6]) + bytes(0, 4) + bytes(1, 2) + bytes(1, 2)
            + bytes(central.count, 4) + bytes(local.count, 4) + bytes(0, 2)
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        try (local + central + end).write(to: url)
        return url
    }

    @Test(arguments: ["../victim", "..", ".", "", "/private/tmp/victim", "a/b"])
    func titleThatLeavesTheFolderIsRefused(title: String) async throws {
        let url = try archive(title: title)
        defer { try? FileManager.default.removeItem(at: url) }
        try await withRuntime { runtime, folder, _ in
            let victim = folder.appendingPathComponent("victim/keep.txt")
            try FileManager.default.createDirectory(
                at: victim.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data("keep".utf8).write(to: victim)
            await #expect(throws: DictionaryLookupRuntime.RuntimeError.self) {
                _ = try await runtime.importArchive(at: url, kind: .term, requiresSecurityScope: false)
            }
            #expect(FileManager.default.fileExists(atPath: victim.path))
        }
    }

    @Test func ordinaryTitlesAreAccepted() throws {
        #expect(try DictionaryArchive.hasSafeTitle(at: fixture))
        let url = try archive(title: "広辞苑 第七版 [2024-01-01] ..v2")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(DictionaryArchive.hasSafeTitle(at: url))
        #expect(!DictionaryArchive.hasSafeTitle(at: URL(fileURLWithPath: "/nonexistent.zip")))
    }

    @Test func openingOnADeviceWithoutTheDictionariesKeepsTheSyncedChoices() async throws {
        let config = AppDictionaryConfig(termDictionaries: [
            Entry(fileName: "B", isEnabled: false, order: 0), Entry(fileName: "A", isEnabled: true, order: 1),
        ])
        try await withRuntime(remote: config) { runtime, _, synced in
            let state = try await runtime.loadState()
            #expect(state[.term].isEmpty)
            #expect(synced() == config)
        }
    }

    @Test func changesHereLeaveTheOtherDevicesEntriesInPlace() async throws {
        let config = AppDictionaryConfig(termDictionaries: [
            Entry(fileName: "Elsewhere", isEnabled: false, order: 0),
        ])
        try await withRuntime(remote: config) { runtime, _, synced in
            let title = try await runtime.importArchive(at: fixture, kind: .term, requiresSecurityScope: false)
            _ = try await runtime.setEnabled(kind: .term, dictionaryID: title, enabled: false)
            #expect(synced()?.termDictionaries == [
                Entry(fileName: "Elsewhere", isEnabled: false, order: 0),
                Entry(fileName: title, isEnabled: false, order: 1),
            ])
            _ = try await runtime.delete(kind: .term, dictionaryID: title)
            #expect(synced()?.termDictionaries.map(\.fileName) == ["Elsewhere"])
        }
    }

    @Test(arguments: AppDictionaryKind.allCases)
    func eachKindIsImportedSwitchedAndDeletedAlone(kind: AppDictionaryKind) async throws {
        var config = AppDictionaryConfig()
        for other in AppDictionaryKind.allCases {
            config[other] = [Entry(fileName: "Elsewhere-\(other)", isEnabled: true, order: 0)]
        }
        try await withRuntime(remote: config) { runtime, _, synced in
            let title = try await runtime.importArchive(at: fixture, kind: kind, requiresSecurityScope: false)
            let state = try await runtime.setEnabled(kind: kind, dictionaryID: title, enabled: false)
            for other in AppDictionaryKind.allCases {
                #expect(state[other].map(\.isEnabled) == (other == kind ? [false] : []))
            }
            let emptied = try await runtime.delete(kind: kind, dictionaryID: title)
            #expect(emptied[kind].isEmpty)
            #expect(synced() == config)
        }
    }

    /// Phones and the synced collection hold configs in this format.
    @Test func theSavedFormatIsUnchanged() throws {
        let saved = """
        {"termDictionaries":[{"fileName":"T","isEnabled":true,"order":0}],\
        "frequencyDictionaries":[{"fileName":"F","isEnabled":false,"order":0}],\
        "pitchDictionaries":[{"fileName":"P","isEnabled":true,"order":0}]}
        """
        let config = try JSONDecoder().decode(AppDictionaryConfig.self, from: Data(saved.utf8))
        #expect(AppDictionaryKind.allCases.map { config[$0].map(\.fileName) } == [["T"], ["F"], ["P"]])
        #expect(try JSONDecoder().decode(AppDictionaryConfig.self, from: JSONEncoder().encode(config)) == config)
    }

    @Test func reorderingMovesOnlyTheDictionariesOnThisDevice() {
        func entries(_ names: String...) -> [Entry] {
            names.enumerated().map { Entry(fileName: $1, isEnabled: true, order: $0) }
        }
        #expect(DictionaryLookupRuntime.merged(entries("C", "A"), into: entries("A", "X", "C")) == entries("C", "X", "A"))
        #expect(DictionaryLookupRuntime.merged(entries("A", "New"), into: entries("X", "A", "A")) == entries("X", "A", "New"))
    }
}
