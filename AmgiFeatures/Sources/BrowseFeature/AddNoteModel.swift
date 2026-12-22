//
//  AddNoteModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import Foundation
import OSLog
import AppCore
import AppShared
import AnkiKit
import AnkiClients
import Dependencies
import SwiftUI
import Theme

/// Data state + load/save logic for the Add Note form. Mirrors the other
/// screen models: the View owns navigation, the toolbar, and dismissal,
/// while the model owns deck/notetype loading, field assembly, and the note
/// write so the form stays testable and the View stays thin.
@Observable
@MainActor
final class AddNoteModel {
    var decks: [DeckInfo] = []
    var notetypeNames: [NotetypeNameId] = []
    var selectedDeckId: DeckID = DeckID(1)
    var selectedNotetypeId: NotetypeID = NotetypeID(0)
    var fieldNames: [String] = []
    var draft = NoteDraft()
    var fieldAudio: [[URL]] = []
    var isSaving = false
    var isLoadingFields = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.notetypesClient) private var notetypesClient
    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.mediaClient) private var mediaClient

    @ObservationIgnored private let preselectedDeckId: DeckID?
    @ObservationIgnored private let initialDraft: AddNoteDraft?

    @ObservationIgnored private var baseline = NoteDraft()
    @ObservationIgnored private var fieldLoadRequest: UUID?

    var hasUnsavedChanges: Bool {
        draft != baseline || hasAudio
    }

    var hasAudio: Bool { fieldAudio.contains { !$0.isEmpty } }

    var canAdd: Bool {
        !isSaving && !isLoadingFields && (!draft.fields.allSatisfy(\.isEmpty) || hasAudio)
    }

    func attachAudio(_ url: URL, toField index: Int) {
        guard !isSaving, fieldAudio.indices.contains(index) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        fieldAudio[index].append(url)
    }

    func removeAudio(_ url: URL, fromField index: Int) {
        guard !isSaving, fieldAudio.indices.contains(index) else { return }
        fieldAudio[index].removeAll { $0 == url }
        try? FileManager.default.removeItem(at: url)
    }

    func discardAudio() {
        for url in fieldAudio.flatMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
        fieldAudio = fieldAudio.map { _ in [] }
    }

    /// Keep recordings only when their named field exists in the new note type.
    func reconcileAudio(with names: [String]) {
        let previous = fieldAudio
        fieldAudio = names.map { name in
            guard let index = fieldNames.firstIndex(of: name), previous.indices.contains(index) else {
                return []
            }
            return previous[index]
        }
        let kept = Set(fieldAudio.flatMap { $0 })
        for url in previous.flatMap({ $0 }) where !kept.contains(url) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Stable recording filenames make a failed note save safe to retry without
    /// uploading a second copy of every clip. Temporary originals stay until success.
    func fieldsWithAudio() async throws -> [String] {
        var fields = draft.fields
        do {
            for (index, clips) in fieldAudio.enumerated() where fields.indices.contains(index) {
                for url in clips {
                    let data = try await Self.contents(of: url)
                    try await mediaClient.save(data, url.lastPathComponent)
                    let marker = "[sound:\(url.lastPathComponent)]"
                    fields[index] += fields[index].isEmpty ? marker : " " + marker
                }
            }
        } catch {
            await removeWrittenMedia()
            throw error
        }
        return fields
    }

    @concurrent private nonisolated static func contents(of url: URL) async throws -> Data {
        try Data(contentsOf: url)
    }

    /// Filenames are unique per clip, so deleting by name only touches this note's copies.
    private func removeWrittenMedia() async {
        for url in fieldAudio.flatMap({ $0 }) {
            try? await mediaClient.delete(url.lastPathComponent)
        }
    }

    init(preselectedDeckId: DeckID? = nil, initialDraft: AddNoteDraft? = nil) {
        self.preselectedDeckId = preselectedDeckId
        self.initialDraft = initialDraft
    }

    func loadData() async {
        // Anki cannot add notes to a filtered deck.
        decks = ((try? await deckClient.fetchAll()) ?? []).filter { !$0.isFiltered }
        let wantedDeck = decks.first { $0.id == preselectedDeckId }?.id
        let defaults = try? await noteClient.defaultsForAdding(wantedDeck)
        selectedDeckId = wantedDeck
            ?? decks.first { $0.id == defaults?.deckID }?.id
            ?? decks.first?.id
            ?? selectedDeckId

        do {
            notetypeNames = try await notetypesClient.listAll()
            // A draft can ask for a note type; it counts only when the user has it.
            let wantedType = initialDraft?.notetypeID.map { NotetypeID($0) }
            let rememberedType = await rememberedNotetype(defaults)
            let chosen = notetypeNames.first { $0.id == wantedType }
                ?? notetypeNames.first { $0.id == rememberedType }
                ?? notetypeNames.first
            if let chosen {
                selectedNotetypeId = chosen.id
                await loadFields()
            }
        } catch {
            Log.browse.error("Error loading notetypes: \(error)")
        }

        if let initialDraft, !initialDraft.tags.isEmpty {
            draft.tags = initialDraft.tags.joined(separator: " ")
        }
        baseline.tags = draft.tags
    }

    /// Image occlusion notes have a form of their own, so that type is no start here.
    private func rememberedNotetype(_ defaults: AddingDefaults?) async -> NotetypeID? {
        guard let id = defaults?.notetypeID, let type = try? await notetypesClient.get(id),
              type.config.originalStockKind != .imageOcclusion
        else { return nil }
        return id
    }

    func loadFields() async {
        guard selectedNotetypeId.rawValue != 0 else { return }
        let request = UUID()
        fieldLoadRequest = request
        isLoadingFields = true
        defer {
            if fieldLoadRequest == request { isLoadingFields = false }
        }
        do {
            let id = selectedNotetypeId
            let names = try await notetypesClient.get(id).fields.map(\.name)
            // A previous async load must not re-map recordings onto stale fields.
            guard fieldLoadRequest == request, selectedNotetypeId == id else { return }
            reconcileAudio(with: names)
            // Pre-fill from the incoming draft by mapping
            // `fieldValues[name] → fieldValues[positionalIndex]` against the
            // notetype's actual field-name list. Names not present on this
            // notetype are silently dropped.
            let blank = names.map { initialDraft?.fieldValues[$0] ?? "" }
            draft.fields = draft.fields == baseline.fields
                ? blank
                : Self.carryOver(draft.fields, from: fieldNames, to: names)
            fieldNames = names
            baseline.fields = blank
        } catch {
            Log.browse.error("Error loading fields: \(error)")
        }
    }

    /// Typed text after a note-type change, the way Anki does it: fields with
    /// the same name keep theirs, the rest fill the empty fields in order.
    static func carryOver(_ values: [String], from old: [String], to new: [String]) -> [String] {
        var remaining = Array(zip(old, values)).filter { !$0.1.isEmpty }
        var result = new.map { name -> String in
            guard let match = remaining.firstIndex(where: { $0.0 == name }) else { return "" }
            return remaining.remove(at: match).1
        }
        for index in result.indices where result[index].isEmpty && !remaining.isEmpty {
            result[index] = remaining.removeFirst().1
        }
        return result
    }

    /// Persist the note. Returns whether the write succeeded; on failure
    /// `errorMessage` carries the reason. Navigation/dismissal stays with
    /// the View.
    func save() async -> Bool {
        guard canAdd else { return false }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let notetypeID = selectedNotetypeId
            let deckID = selectedDeckId
            let fields = try await fieldsWithAudio()
            let tagList = draft.tagList
            do {
                try await noteClient.add(notetypeID, fields, tagList, deckID)
            } catch {
                await removeWrittenMedia()
                throw error
            }
            discardAudio()
            return true
        } catch {
            errorMessage = L("Failed to add note: \(error.localizedDescription)")
            return false
        }
    }
}
