//
//  CardPicture.swift
//  ReviewFeature
//

import AmgiCardWeb
import Foundation
import Theme

/// A picture of a card on its way to the full-screen viewer.
enum CardPicture {
    /// A copy to look at: the viewer can write on what it shows, and must not
    /// write into the collection. Nil when the picture is not in the collection.
    static func file(for url: URL, in mediaFolder: URL?) -> URL? {
        let source = url.isFileURL ? url : CardAssetPath.resolve(url: url, mediaRoot: mediaFolder, bundleRoot: nil)
        guard let source else { return nil }
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("card-picture", isDirectory: true)
            .appendingPathComponent(L("Picture"))
            .appendingPathExtension(source.pathExtension)
        do {
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.createDirectory(
                at: copy.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try FileManager.default.copyItem(at: source, to: copy)
            return copy
        } catch {
            return nil
        }
    }
}
