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

/// The tags that Browse adds to the selected notes or removes from them.
@Observable
@MainActor
final class BatchTagModel {
    enum Mode: Hashable { case add, remove }

    var mode = Mode.add {
        didSet { checkedTags = [] }
    }
    var checkedTags: Set<String> = []
    var search = ""
    private(set) var allTags: [String] = []
    /// The tags that at least one of the notes carries.
    private(set) var noteTags: [String] = []
    private(set) var isLoading = true
    private(set) var isApplying = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.tagClient) private var tagClient
    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored private let noteIDs: [NoteID]

    init(noteIDs: Set<NoteID>) {
        self.noteIDs = Array(noteIDs)
    }

    var noteCount: Int { noteIDs.count }

    /// Removing offers only what the notes carry.
    var tags: [String] { mode == .add ? allTags : noteTags }

    var shownTags: [String] {
        search.isEmpty ? tags : tags.filter { $0.localizedStandardContains(search) }
    }

    func loadTags() async {
        defer { isLoading = false }
        do {
            allTags = try await tagClient.getAllTags().sorted()
            let notes = try await noteClient.fetchAll(noteIDs)
            noteTags = Set(notes.flatMap { $0.tags.split(separator: " ").map(String.init) }).sorted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggle(_ tag: String) {
        if checkedTags.remove(tag) == nil { checkedTags.insert(tag) }
    }

    /// Lists and checks a tag that is not in the collection yet.
    func addNewTag(_ name: String) {
        // A space separates tags, so "heart valve" makes two of them.
        for tag in name.split(whereSeparator: \.isWhitespace).map(String.init) {
            checkedTags.insert(tag)
            if !allTags.contains(tag) { allTags = (allTags + [tag]).sorted() }
        }
    }

    /// Changes every note in one step to undo. False when that failed;
    /// `errorMessage` then says why.
    func apply() async -> Bool {
        isApplying = true
        defer { isApplying = false }
        let tags = checkedTags.sorted().joined(separator: " ")
        do {
            switch mode {
            case .add: try await tagClient.addTagToNotes(tags, noteIDs)
            case .remove: try await tagClient.removeTagFromNotes(tags, noteIDs)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
