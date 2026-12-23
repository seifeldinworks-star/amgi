//
//  RwkvWeightsTests.swift
//  AnkiClientsTests
//

@testable import AnkiClients
import CryptoKit
import Foundation
import Testing

@Suite struct RwkvWeightsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let weights = Data("weights".utf8)

    private func client(expecting data: Data) -> RwkvWeightsClient {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return .live(in: folder, digest: digest) { [weights] _ in weights }
    }

    @Test func theFileIsKeptUntilItIsRemoved() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = client(expecting: weights)
        #expect(client.file() == nil)
        try await client.download()
        #expect(try Data(contentsOf: #require(client.file())) == weights)
        try client.remove()
        #expect(client.file() == nil)
    }

    @Test func anOlderVersionMakesRoomForTheNewOne() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try weights.write(to: folder.appending(path: "older.bin"))
        let client = client(expecting: weights)
        #expect(client.file() == nil)
        try await client.download()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [client.file()?.lastPathComponent])
    }

    @Test func anotherFileIsNotKept() async {
        let client = client(expecting: Data("other".utf8))
        await #expect(throws: URLError.self) { try await client.download() }
        #expect(client.file() == nil)
    }
}
