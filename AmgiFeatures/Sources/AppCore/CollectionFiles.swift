package import Foundation

package enum CollectionFiles {
    private static let collection = "collection.anki2"
    private static let media = "media"
    private static let mediaDatabase = "media.db"

    private static let databases = [collection, mediaDatabase].flatMap { name in
        [name, name + "-wal", name + "-shm", name + "-journal"]
    } + ["collection.before-sync.anki2", "media-synced.json", "rwkv-memory.bin", "rwkv-memory.new"]

    package static func directory(in root: URL, profileID: String) throws -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !profileID.isEmpty, profileID.unicodeScalars.allSatisfy(allowed.contains) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let profile = root.appendingPathComponent(profileID, isDirectory: true)
        try validate(root, type: .typeDirectory)
        try validate(profile, type: .typeDirectory)
        try validate(profile.appendingPathComponent(media), type: .typeDirectory)
        for name in databases {
            try validate(profile.appendingPathComponent(name), type: .typeRegular)
        }
        return profile
    }

    /// Moves the collection from before profiles existed into `target`.
    static func migrateUnprofiled(from root: URL, to target: URL) {
        let fm = FileManager.default
        func exists(_ name: String, in folder: URL) -> Bool {
            fm.fileExists(atPath: folder.appendingPathComponent(name).path)
        }
        guard exists(collection, in: root), !exists(collection, in: target) else { return }
        try? fm.createDirectory(at: target, withIntermediateDirectories: true)
        for name in [collection, media, mediaDatabase] where exists(name, in: root) && !exists(name, in: target) {
            try? fm.moveItem(at: root.appendingPathComponent(name), to: target.appendingPathComponent(name))
        }
    }

    package static func remove(in root: URL, profileID: String) throws {
        let profile = try directory(in: root, profileID: profileID)
        for name in databases + [media] {
            do { try FileManager.default.removeItem(at: profile.appendingPathComponent(name)) }
            catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile { continue }
        }
    }

    private static func validate(_ url: URL, type: FileAttributeType) throws {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == type else {
                throw CocoaError(.fileReadInvalidFileName)
            }
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {}
    }
}
