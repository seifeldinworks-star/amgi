//
//  DeckClient+Preview.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 13.05.2026.
//

#if DEBUG
import AnkiKit
import Dependencies

extension DeckClient {
    /// Deterministic in-memory client used by SwiftUI `#Preview` blocks.
    /// Reads return canned `AnkiKit` fixtures; writes are no-ops.
    public static let previewValue = DeckClient(
        fetchAll: { DeckTreeNode.sampleTree.flattened() },
        fetchTree: { DeckTreeNode.sampleTree },
        countsForDeck: { _ in .sampleLight },
        fetchCurrent: { DeckTreeNode.sampleTree.flattened()[0] },
        setCurrent: { _ in },
        create: { _ in DeckID(999) },
        rename: { _, _ in },
        delete: { _ in },
        rebuildFilteredDeck: { _ in 0 },
        emptyFilteredDeck: { _ in },
        fillFilteredDeck: { _, _, _ in DeckID(1) },
        buildFilteredDeck: { _, _ in DeckID(1) },
        setNewLimit: { _, _ in },
        extendLimits: { _, _, _ in },
        fetchDeckConfigContext: { _ in
            throw PreviewClientError.notImplementedInPreview("fetchDeckConfigContext")
        },
        getDeckConfig: { _ in
            throw PreviewClientError.notImplementedInPreview("getDeckConfig")
        },
        updateDeckConfigs: { _ in },
        computeFsrsParams: { _ in
            throw PreviewClientError.notImplementedInPreview("computeFsrsParams")
        },
        stopOptimizing: {},
        simulateFsrsReview: { _ in
            throw PreviewClientError.notImplementedInPreview("simulateFsrsReview")
        },
        simulateFsrsWorkload: { _ in
            throw PreviewClientError.notImplementedInPreview("simulateFsrsWorkload")
        },
        selectDeckPreset: { _, _, _ in },
        createDeckPreset: { _, _, _, _ in },
        deleteDeckPreset: { _, _, _, _ in }
    )
}

/// Thrown by preview-only client implementations when a real backend
/// call would be required to honour the request. Catch and ignore at
/// the call site, or replace the surrounding `previewValue` with a
/// per-preview override via `withDependencies`.
public enum PreviewClientError: Error, CustomStringConvertible {
    case notImplementedInPreview(String)

    public var description: String {
        switch self {
        case .notImplementedInPreview(let what):
            return "PreviewClientError: \(what) is not implemented in previewValue."
        }
    }
}
#endif
