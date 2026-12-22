//
//  TemplatePreviewModel.swift
//  TemplatesFeature
//

import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import Theme

/// Draws a card template that is not saved yet, with the fields of a real
/// note: the given one, or else the newest note of this type.
@Observable
@MainActor
final class TemplatePreviewModel {
    enum State: Equatable {
        case loading
        case failed(String)
        /// Neither side has anything to show.
        case empty
        case loaded(front: String, back: String)
    }

    private(set) var state: State = .loading
    let notetype: Notetype
    let templateIndex: Int
    private let noteId: NoteID?

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.cardRenderingService) private var cardRenderingService

    init(notetype: Notetype, templateIndex: Int, noteId: NoteID?) {
        self.notetype = notetype
        self.templateIndex = templateIndex
        self.noteId = noteId
    }

    var templateName: String {
        notetype.templates.indices.contains(templateIndex)
            ? notetype.templates[templateIndex].name : L("No template selected.")
    }

    func load() async {
        guard notetype.templates.indices.contains(templateIndex) else {
            state = .failed(templateName)
            return
        }
        do {
            let fields = try await sampleFields()
            let card = try await Task.detached(priority: .userInitiated) {
                [notetype, templateIndex, cardRenderingService] in
                try cardRenderingService.renderUncommittedCard(notetype, templateIndex, fields)
            }.value
            let hasContent = [card.frontHTML, card.backHTML].contains {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            state = hasContent ? .loaded(front: card.frontHTML, back: card.backHTML) : .empty
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func sampleFields() async throws -> [String] {
        if let noteId, let note = try await noteClient.fetch(noteId) { return note.fields }
        if let newest = try await noteClient.search("mid:\(notetype.id.rawValue)", .newest).first,
           let note = try await noteClient.fetch(newest) { return note.fields }
        return makeEmptySampleFields(fieldCount: notetype.fields.count)
    }
}
