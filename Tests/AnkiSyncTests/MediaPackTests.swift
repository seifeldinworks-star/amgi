@testable import AnkiSync
import Foundation
import Testing

struct MediaPackTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("pack-\(UUID().uuidString)")

    @Test func filesArriveWhole() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (from, to) = try folders()
        let big = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try big.write(to: from.appendingPathComponent("big.jpg"))
        try Data().write(to: from.appendingPathComponent("empty.txt"))
        try Data("new\n[]".utf8).write(to: from.appendingPathComponent("صورة é.png"))
        try Data("old, and longer".utf8).write(to: to.appendingPathComponent("صورة é.png"))
        try MediaPack.setChanged(1_700_000_000, from.appendingPathComponent("big.jpg"))

        let pack = root.appendingPathComponent("pack")
        try MediaPack.pack(["big.jpg", "gone.jpg", "empty.txt", "صورة é.png"], from: from, to: pack)
        let names = try MediaPack.unpack(pack, to: to).map(\.name)
        #expect(MediaPack.isAllowed(String(repeating: "ع", count: 255)))

        #expect(names == ["big.jpg", "empty.txt", "صورة é.png"])
        #expect(try Data(contentsOf: to.appendingPathComponent("big.jpg")) == big)
        #expect(try MediaPack.list(to) == MediaPack.list(from))
        #expect(try MediaPack.list(to)["big.jpg"]?.changed == 1_700_000_000)
    }

    @Test func cutPackLeavesNoHalfFile() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (from, to) = try folders()
        try Data(repeating: 1, count: 1000).write(to: from.appendingPathComponent("a.jpg"))
        let pack = root.appendingPathComponent("pack")
        try MediaPack.pack(["a.jpg"], from: from, to: pack)
        try Data(contentsOf: pack).dropLast(10).write(to: pack)

        #expect(throws: CocoaError.self) { try MediaPack.unpack(pack, to: to) }
        #expect(try MediaPack.list(to).isEmpty)
    }

    @Test(arguments: ["../out.jpg", "a/b.jpg", ".hidden", "", "a\u{0}.jpg"])
    func namesOutsideTheFolderAreRefused(name: String) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (_, to) = try folders()
        let pack = root.appendingPathComponent("pack")
        let list = try JSONEncoder().encode([MacConnection.MediaFile(name: name, size: 1, changed: 0)])
        try (list + Data("\nx".utf8)).write(to: pack)
        #expect(throws: CocoaError.self) { try MediaPack.unpack(pack, to: to) }
    }

    private func folders() throws -> (URL, URL) {
        let (from, to) = (root.appendingPathComponent("from"), root.appendingPathComponent("to"))
        for folder in [from, to] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return (from, to)
    }
}
