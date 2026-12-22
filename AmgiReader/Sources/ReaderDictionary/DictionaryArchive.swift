import Foundation

/// Reads the title out of a dictionary zip before the importer sees it.
///
/// The importer uses the title as a folder name and deletes that folder when
/// the import fails, so a title such as `../../other` would reach files
/// outside the dictionary folder.
enum DictionaryArchive {
    static func hasSafeTitle(at url: URL) -> Bool {
        guard let zip = try? Data(contentsOf: url, options: .alwaysMapped) else { return false }
        let titles = indexFiles(in: zip).map { data in
            (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["title"] as? String
        }
        return !titles.isEmpty && titles.allSatisfy { $0.map(isSafeFolderName) ?? false }
    }

    static func isSafeFolderName(_ title: String) -> Bool {
        !title.isEmpty && title != "." && title != ".." && !title.contains { $0 == "/" || $0 == "\0" }
    }

    /// The contents of every entry named `index.json` in the zip.
    private static func indexFiles(in zip: Data) -> [Data] {
        func number(_ offset: Int, _ bytes: Int) -> Int? {
            guard offset >= 0, offset + bytes <= zip.count else { return nil }
            return (0..<bytes).reduce(0) { $0 | Int(zip[offset + $1]) << (8 * $1) }
        }
        guard let end = zip.range(of: Data([0x50, 0x4b, 5, 6]), options: .backwards)?.lowerBound,
              var entry = number(end + 16, 4) else { return [] }
        var files: [Data] = []
        while number(entry, 4) == 0x0201_4b50,
              let method = number(entry + 10, 2), let size = number(entry + 20, 4),
              let nameSize = number(entry + 28, 2), let extraSize = number(entry + 30, 2),
              let commentSize = number(entry + 32, 2), let header = number(entry + 42, 4),
              entry + 46 + nameSize <= zip.count {
            if zip[(entry + 46)..<(entry + 46 + nameSize)] == Data("index.json".utf8),
               let headerName = number(header + 26, 2), let headerExtra = number(header + 28, 2) {
                let start = header + 30 + headerName + headerExtra
                guard start + size <= zip.count else { return [] }
                let raw = zip.subdata(in: start..<(start + size))
                // `.zlib` is what Foundation calls the raw deflate that zip uses.
                guard let file = method == 0 ? raw : try? (raw as NSData).decompressed(using: .zlib) as Data
                else { return [] }
                files.append(file)
            }
            entry += 46 + nameSize + extraSize + commentSize
        }
        return files
    }
}
