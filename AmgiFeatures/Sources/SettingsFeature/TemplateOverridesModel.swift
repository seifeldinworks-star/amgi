//
//  TemplateOverridesModel.swift
//  SettingsFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import ReviewCore
import Theme

@Observable
@MainActor
final class TemplateOverridesModel {
    /// "Notetype · Template" for each override. One whose notetype is gone has none.
    private(set) var names: [String: String] = [:]

    @ObservationIgnored @Dependency(\.notetypesClient) private var notetypesClient

    func loadNames(for keys: [String]) async {
        var notetypes: [NotetypeID: Notetype] = [:]
        var names: [String: String] = [:]
        for key in keys {
            guard let (id, ordinal) = TemplateRenderOverrides.template(for: key) else { continue }
            if notetypes[id] == nil { notetypes[id] = try? await notetypesClient.get(id) }
            guard let notetype = notetypes[id] else { continue }
            let template = notetype.templates.indices.contains(ordinal)
                ? notetype.templates[ordinal].name : L("Card \(ordinal + 1)")
            names[key] = "\(notetype.name) · \(template)"
        }
        guard !Task.isCancelled else { return }
        self.names = names
    }
}
