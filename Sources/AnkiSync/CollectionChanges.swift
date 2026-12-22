import CryptoKit
import Foundation

/// The blocks in which a collection file differs from another one, so that a
/// sync need not send a whole collection twice.
///
/// They travel as a line of JSON and then the blocks one after another.
enum CollectionChanges {
    private struct Line: Codable {
        let size: Int
        let sha256: String
        let blocks: [Int]
    }

    private static let block = 16 * 1024
    private static let hashSize = 32

    /// Writes how `file` differs from the one with the hashes `known`, which
    /// holds the SHA-256 of every block one after another.
    static func write(of file: URL, since known: Data, to changes: URL) throws {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var (size, whole, blocks) = (0, SHA256(), [Int]())
        while let data = try input.read(upToCount: block), !data.isEmpty {
            whole.update(data: data)
            let index = size / block
            let start = known.startIndex + index * hashSize
            if start + hashSize > known.endIndex || known[start..<start + hashSize] != Data(SHA256.hash(data: data)) {
                blocks.append(index)
            }
            size += data.count
        }
        let line = Line(size: size, sha256: whole.finalize().hex, blocks: blocks)
        try (JSONEncoder().encode(line) + Data("\n".utf8)).write(to: changes)
        let output = try FileHandle(forWritingTo: changes)
        defer { try? output.close() }
        try output.seekToEnd()
        for index in blocks {
            try input.seek(toOffset: UInt64(index * block))
            try output.write(contentsOf: input.read(upToCount: block) ?? Data())
        }
    }

    /// Changes `file` in place. Throws when the result is not what was sent.
    static func apply(_ changes: URL, to file: URL) throws {
        let input = try FileHandle(forReadingFrom: changes)
        defer { try? input.close() }
        let line = try JSONDecoder().decode(Line.self, from: MediaPack.readLine(input))
        let output = try FileHandle(forUpdating: file)
        defer { try? output.close() }
        for index in line.blocks {
            guard index >= 0, index < (line.size + block - 1) / block,
                  let data = try input.read(upToCount: min(block, line.size - index * block))
            else { throw CocoaError(.fileReadCorruptFile) }
            try output.seek(toOffset: UInt64(index * block))
            try output.write(contentsOf: data)
        }
        try output.truncate(atOffset: UInt64(line.size))
        try output.seek(toOffset: 0)
        var whole = SHA256()
        while let data = try output.read(upToCount: 1 << 20), !data.isEmpty { whole.update(data: data) }
        guard whole.finalize().hex == line.sha256 else { throw CocoaError(.fileReadCorruptFile) }
    }
}
