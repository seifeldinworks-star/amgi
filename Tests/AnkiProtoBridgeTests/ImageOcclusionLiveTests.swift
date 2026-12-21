//
//  ImageOcclusionLiveTests.swift
//  AnkiProtoBridgeTests
//

import AnkiBackend
import AnkiKit
@testable import AnkiProtoBridge
import Foundation
import Testing

@Suite struct ImageOcclusionLiveTests {
    /// Masks sharing a card number come back as one occlusion with several
    /// shapes. Reading only the first one deleted the others on save.
    @Test func groupedMasksAndLabelsSurviveLoading() throws {
        try withScratchCollection("io-grouped") { backend, dir in
            let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
            let image = dir.appendingPathComponent("pic.png")
            try #require(Data(base64Encoded: png)).write(to: image)
            try FileManager.default.createDirectory(
                at: dir.appendingPathComponent("media"), withIntermediateDirectories: true
            )
            try backend.invoke(.addImageOcclusionNotetype)
            let names = try backend.invoke(.notetypeNames)
            let notetype = try #require(names.first { $0.name == "Image Occlusion" })
            let occlusions = [
                "{{c0::image-occlusion:text:left=.1:top=.1:text=ratio 1\\:2}}",
                "{{c1::image-occlusion:rect:left=.1:top=.1:width=.1:height=.1}}",
                "{{c1::image-occlusion:rect:left=.3:top=.3:width=.1:height=.1}}",
                "{{c2::image-occlusion:rect:left=.5:top=.5:width=.1:height=.1}}",
            ].joined(separator: "\n")
            try backend.invoke(.addImageOcclusionNote(
                imagePath: image.path, occlusions: occlusions, header: "", backExtra: "",
                tags: [], notetypeId: notetype.id
            ))

            let id = try #require(try backend.invoke(.searchNoteIds(query: "")).first)
            #expect(try backend.invoke(.getImageOcclusionNote(noteId: id)).occlusions == occlusions)
        }
    }
}
