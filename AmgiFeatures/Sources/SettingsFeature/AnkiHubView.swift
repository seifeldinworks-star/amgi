//
//  AnkiHubView.swift
//  SettingsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import SwiftUI
import Theme

/// How the AnKing deck gets from AnkiHub onto the phone, and whether it is here.
struct AnkiHubView: View {
    @Dependency(\.collectionStore) private var store
    @Dependency(\.noteClient) private var noteClient
    /// Nil until they are counted.
    @State private var notes: Int?

    var body: some View {
        SettingsPage {
            SettingsGroup {
                SettingsValueRow(
                    title: L("Notes from AnkiHub"),
                    value: notes.map { $0.formatted() } ?? "…",
                    systemImage: "rectangle.stack",
                    isMuted: notes == 0
                )
                SettingsSeparator()
                Link(destination: URL(string: "https://www.ankihub.net/step-deck")!) {
                    SettingsValueRow(title: L("AnKing deck"), value: "ankihub.net", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.plain)
            }
            .padding(.top, AmgiSpacing.lg)
            SettingsFootnote(L("AnkiHub lets only its own Anki add-on download its decks, so Ranvier cannot sign in there. The deck comes over from Anki on your computer. You need your own AnkiHub membership."))

            SettingsSectionHeader(title: L("On Your Computer"))
            SettingsFootnote(L("1. Subscribe to the AnKing deck on ankihub.net."))
            SettingsFootnote(L("2. In Anki, install the AnkiHub add-on with the code 1322529746 and sign in."))
            SettingsFootnote(L("3. Press Sync in Anki. The add-on puts the deck into your collection."))

            SettingsSectionHeader(title: L("On This Phone"))
            SettingsGroup {
                SettingsRowLink(title: L("Sync with Your Mac"), systemImage: "arrow.triangle.2.circlepath") {
                    SyncSettingsView()
                }
            }
            SettingsFootnote(L("Cards, images and progress come along, and later updates too: sync Anki first, then Ranvier."))
            SettingsFootnote(L("Without a Mac, export the deck in Anki as an .apkg file with its images, send it to this phone and open it with Ranvier."))
        }
        .navigationTitle(L("AnKing Deck"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.generation) {
            notes = (try? await noteClient.search(AnkiHub.search, nil))?.count
        }
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    let _ = prepareDependencies { $0.noteClient.search = { _, _ in [NoteID(1), NoteID(2)] } }
    return NavigationStack { AnkiHubView() }
}
#endif
