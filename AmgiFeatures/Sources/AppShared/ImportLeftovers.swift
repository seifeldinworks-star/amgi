package import Foundation

package enum ImportLeftovers {
    /// Removes packages copied to `folder` for import or sharing, and the
    /// engine's `.tmp…` working files.
    package static func remove(in folder: URL, olderThan cutoff: Date) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]
        )) ?? []
        for file in files where PackageKind(file) != nil || file.lastPathComponent.hasPrefix(".tmp") {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
