public import Foundation

/// Several media files in one: a line of JSON that lists them, then their
/// contents one after another.
public enum MediaPack {
    private static let chunk = 1 << 20

    /// Leaves out files that are gone.
    public static func pack(_ names: [String], from folder: URL, to pack: URL) throws {
        let files = names.compactMap { describe($0, in: folder) }
        try (JSONEncoder().encode(files) + Data("\n".utf8)).write(to: pack)
        let output = try FileHandle(forWritingTo: pack)
        defer { try? output.close() }
        try output.seekToEnd()
        for file in files {
            let input = try FileHandle(forReadingFrom: folder.appendingPathComponent(file.name))
            defer { try? input.close() }
            try copy(file.size, from: input, to: output)
        }
    }

    /// Puts each file in `folder` whole, with the time it was changed.
    public static func unpack(_ pack: URL, to folder: URL) throws -> [MacConnection.MediaFile] {
        let input = try FileHandle(forReadingFrom: pack)
        defer { try? input.close() }
        let files = try JSONDecoder().decode([MacConnection.MediaFile].self, from: readLine(input))
        let draft = pack.appendingPathExtension("file")
        defer { try? FileManager.default.removeItem(at: draft) }
        for file in files {
            guard isAllowed(file.name), file.size >= 0 else { throw CocoaError(.fileReadInvalidFileName) }
            try Data().write(to: draft)
            let output = try FileHandle(forWritingTo: draft)
            do {
                defer { try? output.close() }
                try copy(file.size, from: input, to: output)
            }
            try setChanged(file.changed, draft)
            let target = folder.appendingPathComponent(file.name)
            if rename(draft.path, target.path) != 0 {
                // Another volume, or a name the system refuses.
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: draft, to: target)
            }
        }
        return files
    }

    /// Reads the first line and leaves `input` right after it.
    static func readLine(_ input: FileHandle) throws -> Data {
        var line = Data()
        while true {
            guard let data = try input.read(upToCount: chunk), !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            line += data
            guard let end = line.firstIndex(of: 0x0A) else { continue }
            try input.seek(toOffset: UInt64(end + 1))
            return line[..<end]
        }
    }

    /// The files in `folder` that take part, by name.
    public static func list(_ folder: URL) throws -> [String: MacConnection.MediaFile] {
        var files: [String: MacConnection.MediaFile] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            guard let file = describe(name, in: folder) else { continue }
            files[file.name] = file
        }
        return files
    }

    public static func setChanged(_ seconds: Int, _ file: URL) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: TimeInterval(seconds))], ofItemAtPath: file.path
        )
    }

    private static func describe(_ name: String, in folder: URL) -> MacConnection.MediaFile? {
        var info = stat()
        let normalized = name.precomposedStringWithCanonicalMapping
        guard isAllowed(normalized),
              lstat(folder.appendingPathComponent(name).path, &info) == 0, info.st_mode & S_IFMT == S_IFREG
        else { return nil }
        return .init(name: normalized, size: Int(info.st_size), changed: info.st_mtimespec.tv_sec)
    }

    static func isAllowed(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && name.unicodeScalars.count <= 255
            && !name.unicodeScalars.contains { "/\\:\0\n".unicodeScalars.contains($0) }
    }

    private static func copy(_ size: Int, from input: FileHandle, to output: FileHandle) throws {
        var left = size
        while left > 0 {
            guard let data = try input.read(upToCount: min(chunk, left)), !data.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try output.write(contentsOf: data)
            left -= data.count
        }
    }
}
