@testable import AnkiSync
import CryptoKit
import Foundation
import Testing

struct CollectionChangesTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("changes-\(UUID().uuidString)")

    private static let block = 16 * 1024
    private static let old = Data((0..<block * 5 + 100).map { UInt8(truncatingIfNeeded: $0 / 7) })

    static let news: [Data] = [
        old, Data(), Data("short".utf8), old + Data(repeating: 9, count: 40_000), old.prefix(block * 2), old.prefix(block * 2 + 1),
        old.prefix(block * 3) + Data([1]) + old.dropFirst(block * 3 + 1),
    ]

    @Test(arguments: news) func fileBecomesTheOther(new: Data) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (file, changes) = try write(old: Self.old, new: new)
        try CollectionChanges.apply(changes, to: file)
        #expect(try Data(contentsOf: file) == new)
    }

    @Test func onlyTheChangedBlockTravels() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (_, changes) = try write(old: Self.old, new: Self.news[6])
        #expect(try Data(contentsOf: changes).count < Self.block + 200)
    }

    @Test func damagedOrMisplacedChangesAreNoticed() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (file, changes) = try write(old: Self.old, new: Self.news[6])
        let sent = try Data(contentsOf: changes)
        for bad in [Data(), sent.dropLast(Self.block), sent.dropLast() + Data([200])] {
            try bad.write(to: changes)
            try Self.old.write(to: file)
            #expect(throws: (any Error).self) { try CollectionChanges.apply(changes, to: file) }
        }
        try sent.write(to: changes)
        try Data("another copy".utf8).write(to: file)
        #expect(throws: (any Error).self) { try CollectionChanges.apply(changes, to: file) }
    }

    private func write(old: Data, new: Data) throws -> (file: URL, changes: URL) {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let (file, other, changes) = (root.appendingPathComponent("old"), root.appendingPathComponent("new"), root.appendingPathComponent("changes"))
        try old.write(to: file)
        try new.write(to: other)
        let hashes = stride(from: 0, to: old.count, by: Self.block).map { Data(SHA256.hash(data: old[$0..<min($0 + Self.block, old.count)])) }
        try CollectionChanges.write(of: other, since: hashes.reduce(Data(), +), to: changes)
        return (file, changes)
    }
}
