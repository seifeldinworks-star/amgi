//
//  ImportHelper.swift
//  AppShared
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import AnkiKit
import AnkiClients
import Dependencies
public import Foundation
import Theme

public enum ImportHelper {
    /// Exports a single deck as an `.apkg` file in the temporary directory and
    /// returns the URL. The default options preserve scheduling, deck configs,
    /// and media — matching upstream Anki's "Export including media" preset.
    public static func exportDeck(
        deckId: DeckID,
        deckName: String,
        withScheduling: Bool = true,
        withDeckConfigs: Bool = true,
        withMedia: Bool = true
    ) async throws -> URL {
        let safeName = deckName
            .replacingOccurrences(of: DeckName.separator, with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let filename = "\(safeName).apkg"
        let tempDir = FileManager.default.temporaryDirectory
        let outPath = tempDir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: outPath)

        @Dependency(\.importExportClient) var importExport
        _ = try await importExport.exportDeckPackage(
            deckId,
            outPath.path,
            withScheduling,
            withDeckConfigs,
            withMedia,
            false  // legacy
        )

        return outPath
    }
}
