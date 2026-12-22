//
//  MainTabView.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AppCore
import AnkiKit
import DecksFeature
import ReaderFeature
import SettingsFeature
import StatsFeature
import SwiftUI
import Theme
import SyncFeature

enum MainTab: Hashable {
    case library, study, stats, settings
}

/// Root tab bar. Pure layout: each tab wraps a feature view in a
/// `NavigationStack`, and reloads by itself through `CollectionStore`. All
/// side effects are forwarded to the host via closures or `\.startSync`, so
/// this view owns no I/O or sync state.
struct MainTabView: View {
    @Binding var selection: MainTab
    let onImport: () -> Void
    let onSelectStudyDeck: (DeckID) -> Void

    @Environment(\.startSync) private var startSync

    var body: some View {
        TabView(selection: $selection) {
            // 1. Library
            Tab(L("Library"), systemImage: "rectangle.stack", value: MainTab.library) {
                NavigationStack {
                    DeckListView(
                        onSwitchProfile: { await switchProfile(to: $0) },
                        onSync: { startSync() },
                        onImport: onImport
                    )
                }
            }
            // 2. Study
            Tab(L("Study"), systemImage: "graduationcap", value: MainTab.study) {
                NavigationStack {
                    StudyLandingView(onSelectDeck: onSelectStudyDeck)
                }
            }
            // 3. Stats
            Tab(L("Stats"), systemImage: "chart.bar", value: MainTab.stats) {
                NavigationStack {
                    StatsDashboardView()
                }
            }
            // 4. Settings
            Tab(L("Settings"), systemImage: "gearshape", value: MainTab.settings) {
                NavigationStack {
                    SettingsView(onSwitchProfile: { await switchProfile(to: $0) })
                }
            }
        }
        .background {
            Button(L("Settings")) { selection = .settings }
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

}
