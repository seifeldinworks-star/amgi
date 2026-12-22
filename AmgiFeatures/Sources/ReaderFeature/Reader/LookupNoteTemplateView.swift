//
//  LookupNoteTemplateView.swift
//  ReaderFeature
//

import AnkiClients
import AnkiKit
import AppCore
import Dependencies
import Sharing
import SwiftUI
import Theme

/// Which deck, note type and fields a note made from a lookup gets.
struct LookupNoteTemplateView: View {
    @Shared(.appStorage(ReaderPreferences.Keys.lookupNoteTemplate))
    private var serialized: String = ""

    @State private var decks: [DeckInfo] = []
    @State private var notetypes: [NotetypeNameId] = []
    @State private var fieldNames: [String] = []
    @State private var loadError: String?

    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.notetypesClient) private var notetypesClient

    private var template: ReaderLookupNoteTemplate { .decode(from: serialized) }

    var body: some View {
        Form {
            if let loadError {
                Section { Label(loadError, systemImage: "exclamationmark.triangle") }
            }
            Section {
                Picker(L("Deck"), selection: binding(\.deckID)) {
                    Text("First deck", bundle: .module).tag(Int64?.none)
                    ForEach(decks) { Text($0.name).tag(Int64?.some($0.id.rawValue)) }
                }
                Picker(L("Note Type"), selection: binding(\.notetypeID)) {
                    Text("First note type", bundle: .module).tag(Int64?.none)
                    ForEach(notetypes, id: \.id) { Text($0.name).tag(Int64?.some($0.id.rawValue)) }
                }
            } footer: {
                Text("The plus button on a lookup result makes a note. Until you choose fields here, the word goes on the front and its meaning on the back.", bundle: .module)
            }
            if !fieldNames.isEmpty {
                Section(L("Fields")) {
                    ForEach(ReaderLookupNoteTemplate.Part.allCases, id: \.self) { part in
                        Picker(part.title, selection: binding(\.fields[part])) {
                            Text("Leave out", bundle: .module).tag(String?.none)
                            ForEach(fieldNames, id: \.self) { Text($0).tag(String?.some($0)) }
                        }
                    }
                }
            }
        }
        .amgiScreenBackground()
        .navigationTitle(L("Notes from lookups"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                decks = try await deckClient.fetchAll().filter { !$0.isFiltered }
                notetypes = try await notetypesClient.listAll()
            } catch {
                loadError = error.localizedDescription
            }
        }
        .task(id: template.notetypeID) { await loadFields() }
    }

    private func loadFields() async {
        guard let id = template.notetypeID else {
            fieldNames = []
            save { $0.fields = [:] }
            return
        }
        do {
            let names = try await notetypesClient.get(NotetypeID(id)).fields.map(\.name)
            guard !Task.isCancelled else { return }
            fieldNames = names
            save { $0.keepFields(in: names) }
        } catch {
            guard !Task.isCancelled else { return }
            fieldNames = []
            loadError = error.localizedDescription
        }
    }

    private func save(_ change: (inout ReaderLookupNoteTemplate) -> Void) {
        var changed = template
        change(&changed)
        guard changed != template else { return }
        $serialized.withLock { $0 = changed.encodedString() }
    }

    private func binding<Value>(_ path: WritableKeyPath<ReaderLookupNoteTemplate, Value>) -> Binding<Value> {
        Binding(get: { template[keyPath: path] }, set: { value in save { $0[keyPath: path] = value } })
    }
}

private extension ReaderLookupNoteTemplate.Part {
    var title: String {
        switch self {
        case .term: L("Word")
        case .reading: L("Reading")
        case .sentence: L("Sentence")
        case .definitions: L("All definitions")
        case .definition1: L("Definition \(1)")
        case .definition2: L("Definition \(2)")
        case .definition3: L("Definition \(3)")
        case .dictionaries: L("Dictionary names")
        case .frequency: L("Frequency")
        case .pitch: L("Pitch")
        case .deinflection: L("Inflection")
        case .matched: L("Matched text")
        case .source: L("Source")
        case .rules: L("Word class")
        }
    }
}

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.deckClient = .previewValue
        $0.notetypesClient.listAll = { [] }
    }
    return NavigationStack { LookupNoteTemplateView() }
}
#endif
