//
//  TagsModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 27.06.2026.
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme

/// The tag list of the collection and the changes to it. Browse changes the
/// tags of chosen notes through `BatchTagModel`.
@Observable
@MainActor
final class TagsModel {
    private(set) var tags = NameHierarchy([])
    var isLoading = true
    /// Non-nil drives the error alert; there is no separate `showError`
    /// flag to keep in sync with it.
    var errorMessage: String?
    var isDeleting = false
    var lastCleanupCount: Int?

    @ObservationIgnored @Dependency(\.tagClient) private var tagClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient

    /// The cards of a tag, and of the tags below it, that a change would reach.
    func studyChange(of tag: String, suspending: Bool) async -> TagStudyChange? {
        let query = "\(DeckSearch.tagTerm(tag)) \(suspending ? "-" : "")is:suspended"
        do {
            return TagStudyChange(tag: tag, suspending: suspending, cards: try await cardClient.search(query))
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// One step to undo, however many cards it covers.
    func apply(_ change: TagStudyChange) async {
        do {
            if change.suspending {
                try await cardClient.suspend(change.cards)
            } else {
                try await cardClient.unsuspend(change.cards)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadTags() async {
        do {
            tags = NameHierarchy(try await tagClient.getAllTags().sorted())
            isLoading = false
        } catch {
            errorMessage = L("Failed to load tags: \(error.localizedDescription)")
            isLoading = false
        }
    }

    /// Returns `true` on success, so the view can close the add sheet.
    func createTag(name: String) async -> Bool {
        do {
            try await tagClient.addTag(name)
            await loadTags()
            return true
        } catch {
            errorMessage = L("Failed to create tag: \(error.localizedDescription)")
            return false
        }
    }

    func deleteTag(_ tag: String) async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await tagClient.removeTag(tag)
            await loadTags()
        } catch {
            errorMessage = L("Failed to delete tag: \(error.localizedDescription)")
        }
    }

    func clearUnusedTags() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            lastCleanupCount = try await tagClient.clearUnusedTags()
            await loadTags()
        } catch {
            errorMessage = L("Failed to clear unused tags: \(error.localizedDescription)")
        }
    }

    /// Returns `true` when the rename actually ran (non-empty, changed name).
    func renameTag(from oldName: String, to newName: String) async -> Bool {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldName else { return false }
        do {
            try await tagClient.renameTag(oldName, trimmed)
            await loadTags()
            return true
        } catch {
            errorMessage = L("Failed to rename tag: \(error.localizedDescription)")
            return false
        }
    }
}
