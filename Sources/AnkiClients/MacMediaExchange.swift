import AnkiSync
import CryptoKit
import Foundation

/// Copies images and sounds that only one side has, and newer versions of
/// those that both have. Never deletes.
struct MacMediaExchange: Sendable {
    typealias Files = [String: MacConnection.MediaFile]

    let connection: MacConnection
    let folder: URL
    /// The names both sides had after the last exchange, by pairing. One that is
    /// gone from a side since was deleted there and does not come back. Another
    /// Mac, or this one paired again, starts without any.
    let record: URL
    let phoneID: String

    struct Plan: Equatable {
        var download: [MacConnection.MediaFile] = []
        var upload: [MacConnection.MediaFile] = []
        /// Same size, other time. Only the contents can tell.
        var compare: [String] = []
    }

    static func plan(mine: Files, theirs: Files, known: Set<String>) -> Plan {
        var plan = Plan()
        // On the Mac "A.jpg" and "a.jpg" are one file, on the phone two.
        let theirNames = Set(theirs.keys.map { $0.lowercased() })
        for (name, their) in theirs {
            guard let my = mine[name] else {
                if !known.contains(name) { plan.download.append(their) }
                continue
            }
            if my.changed == their.changed && my.size == their.size { continue }
            if my.size == their.size {
                plan.compare.append(name)
            } else if my.changed > their.changed {
                plan.upload.append(my)
            } else {
                plan.download.append(their)
            }
        }
        for (name, my) in mine where theirs[name] == nil && !known.contains(name) && !theirNames.contains(name.lowercased()) {
            plan.upload.append(my)
        }
        return plan
    }

    func run(progress: @escaping @Sendable (_ done: Int, _ total: Int) -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let known = Self.known(in: record, for: phoneID)
        let mine = try MediaPack.list(folder)
        let theirs = Dictionary(try await connection.mediaList().map { ($0.name, $0) }) { first, _ in first }
        var plan = Self.plan(mine: mine, theirs: theirs, known: known)
        var shared = Set(mine.keys).intersection(theirs.keys)
        // Written even when the exchange stops halfway, with what both sides have by then.
        defer {
            let kept = known.filter { mine[$0] != nil || theirs[$0] != nil }
            Self.remember(shared.union(kept), in: record, for: phoneID)
        }

        for names in Self.batches(plan.compare, size: { _ in 0 }) {
            try Task.checkCancellation()
            let hashes = try await connection.mediaHashes(names)
            for name in names {
                guard let my = mine[name], let their = theirs[name], let hash = hashes[name] else { continue }
                let file = folder.appendingPathComponent(name)
                if try Self.hash(of: file) == hash {
                    // So the next sync need not compare them again.
                    try MediaPack.setChanged(their.changed, file)
                } else if my.changed > their.changed {
                    plan.upload.append(my)
                } else {
                    plan.download.append(their)
                }
            }
        }
        try checkSpace(for: plan.download)

        let total = plan.download.count + plan.upload.count
        var done = 0
        progress(done, total)
        for batch in Self.batches(plan.download, size: \.size) {
            try Task.checkCancellation()
            let pack = try await connection.media(batch.map(\.name))
            defer { try? FileManager.default.removeItem(at: pack) }
            shared.formUnion(try MediaPack.unpack(pack, to: folder).map(\.name))
            done += batch.count
            progress(done, total)
        }
        for batch in Self.batches(plan.upload, size: \.size) {
            try Task.checkCancellation()
            let pack = FileManager.default.temporaryDirectory.appendingPathComponent("mac-media-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: pack) }
            try MediaPack.pack(batch.map(\.name), from: folder, to: pack)
            try await connection.add(mediaPack: pack)
            shared.formUnion(batch.map(\.name))
            done += batch.count
            progress(done, total)
        }
    }

    static func known(in record: URL, for phoneID: String) -> Set<String> {
        (try? JSONDecoder().decode([String: Set<String>].self, from: Data(contentsOf: record)))?[phoneID] ?? []
    }

    static func remember(_ names: Set<String>, in record: URL, for phoneID: String) {
        try? JSONEncoder().encode([phoneID: names]).write(to: record, options: .atomic)
    }

    private func checkSpace(for files: [MacConnection.MediaFile]) throws {
        let needed = Int64(files.reduce(0) { $0 + $1.size })
        #if os(watchOS)
        let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity.map(Int64.init)
        #else
        let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        #endif
        guard let free, free < needed + 200_000_000 else { return }
        throw MacConnection.Refusal(
            reason: "disk_full",
            message: "The cards are synced. The images and sounds need \(needed.formatted(.byteCount(style: .file))), more than this device has free."
        )
    }

    /// Enough for speed, small enough that a dropped connection costs little.
    static func batches<File>(_ files: [File], size: (File) -> Int) -> [[File]] {
        var batches: [[File]] = []
        var room = 0
        for file in files {
            if let last = batches.indices.last, batches[last].count < 200, room >= size(file) {
                batches[last].append(file)
            } else {
                batches.append([file])
                room = 32_000_000
            }
            room -= size(file)
        }
        return batches
    }

    private static func hash(of file: URL) throws -> String {
        try Insecure.SHA1.hash(data: Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }
}
