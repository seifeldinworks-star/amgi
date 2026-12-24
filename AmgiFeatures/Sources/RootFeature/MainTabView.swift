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
import UI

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
    @State private var medical = MedicalStatsModel()
    @State private var isAddingQuestions = false

    var body: some View {
        TabView(selection: $selection) {
            // 1. Library
            Tab(value: MainTab.library) {
                NavigationStack {
                    DeckListView(
                        onSwitchProfile: { await switchProfile(to: $0) },
                        onSync: { startSync() },
                        onImport: onImport,
                        onSolvedQuestions: { isAddingQuestions = true }
                    )
                }
            } label: { label(L("Library"), .library) }
            // 2. Study
            Tab(value: MainTab.study) {
                NavigationStack {
                    StudyLandingView(onSelectDeck: onSelectStudyDeck) {
                        TodayCard(model: medical, onStart: onSelectStudyDeck)
                    }
                }
            } label: { label(L("Study"), .study) }
            // 3. Stats
            Tab(value: MainTab.stats) {
                NavigationStack {
                    StatsDashboardView(medical: medical)
                }
            } label: { label(L("Stats"), .stats) }
            // 4. Settings
            Tab(value: MainTab.settings) {
                NavigationStack {
                    SettingsView(onSwitchProfile: { await switchProfile(to: $0) })
                }
            } label: { label(L("Settings"), .settings) }
        }
        .sheet(isPresented: $isAddingQuestions) { AddQuestionsSheet { await medical.loadLog() } }
        .background {
            Button(L("Settings")) { selection = .settings }
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private func label(_ title: String, _ icon: AmgiIcon) -> some View {
        Label { Text(title) } icon: { icon.tabImage.renderingMode(.original) }
    }
}
