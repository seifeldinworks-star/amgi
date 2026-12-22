//
//  BatchTagModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 26.06.2026.
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation

/// Tag listing + batch-apply I/O for the browse multi-select tag sheet. Owns
/// the `tagClient` dependency, the known-tags list, and the apply-in-flight
/// flag so the view carries no `@Dependency`; the per-tag checkbox selection
/// and the new-tag draft stay on the view.
@Observable
@MainActor
final class BatchTagModel {
    var allTags: [String] = []
    var isApplying = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.tagClient) private var tagClient

    func loadTags() async {
        if let tags = try? await tagClient.getAllTags() {
            allTags = tags.sorted()
        }
    }

    /// False when a tag could not be added; `errorMessage` then says why.
    func apply(noteIDs: Set<NoteID>, tags: Set<String>) async -> Bool {
        isApplying = true
        defer { isApplying = false }
        do {
            for tag in tags { try await tagClient.addTagToNotes(tag, Array(noteIDs)) }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
