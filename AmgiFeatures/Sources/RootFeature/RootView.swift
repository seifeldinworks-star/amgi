//
//  RootView.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

public import SwiftUI
import AppCore
import AppShared
import Theme
import UI
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import ReaderFeature
import ReviewFeature
import Sharing
import SyncFeature
import SettingsFeature

/// The app's whole view composition. The host target supplies only `@main`.
///
/// Owns the routing between onboarding, the tab bar, and the startup-error
/// screen; the cross-cutting flows above the tabs (sync, deck import, the
/// review cover); and the root chrome (`.themedRoot()`, the app font, the
/// profile re-id, the deep link, the scene-phase widget refresh).
public struct RootView: View {
    public init() {
        appFont.applyToNavigationBars()
    }

    @Shared(.onboardingCompleted) private var onboardingCompleted
    @Environment(\.scenePhase) private var scenePhase
    @Shared(.appFont) private var appFont

    @Dependency(\.collectionStore) private var store
    @Dependency(\.schedulerClient) private var schedulerClient
    @Bindable private var accountStore = AccountStore.shared

    @State private var tab = MainTab.library
    @State private var pendingReviewDeckId: DeckID?
    @State private var showImport = false
    /// A deck file opened from Files, AirDrop or a share sheet.
    @State private var openedPackage: URL?
    @State private var wordSheet: WordSpotlightSheet?
    private let wordSpotlight = WordSpotlightController.shared
    @State private var lastLoad = Date()

    public var body: some View {
        routed
            // Rebuild the entire view tree when the active profile changes —
            // every screen holds state derived from the previously open
            // collection. `.id(_:)` sets identity for `routed` and its
            // subtree only; it does not touch state held on `RootView`
            // itself, so that needs the explicit clear below.
            .id(CollectionLifecycle.shared.presentationID)
            .onChange(of: CollectionLifecycle.shared.presentationID) { tab = .library }
            .onChange(of: accountStore.selectedID) {
                pendingReviewDeckId = nil
                wordSheet = nil
            }
            .task(id: store.generation) {
                guard AmgiRoot.startupError == nil else { return }
                await wordSpotlight.refresh()
            }
            .task(id: store.generation) {
                guard AmgiRoot.startupError == nil else { return }
                await StudyReminder.shared.refresh()
            }
            .task(id: store.generation, priority: .utility) {
                guard AmgiRoot.startupError == nil else { return }
                // The comparison in the statistics shows what went wrong.
                try? await schedulerClient.prepareDates()
            }
            .onChange(of: wordSpotlight.pendingLink, initial: true) { _, link in
                guard let link else { return }
                wordSheet = .word(link)
                wordSpotlight.pendingLink = nil
            }
            .onChange(of: scenePhase) { oldPhase, newPhase in
                if newPhase == .active {
                    Task { await writeWidgetSnapshot() }
                    Task { await wordSpotlight.refreshIfNeeded() }
                    Task { await StudyReminder.shared.refresh() }
                }
                if newPhase == .background { AutomaticBackup.shared.runInBackground() }
                // A suspended app can resume past the scheduler's day
                // rollover; due counts and today's stats would otherwise
                // stay frozen until the next mutation (#64).
                if oldPhase == .background, newPhase != .background {
                    refreshIfDayRolledOver()
                }
            }
            .onOpenURL { url in
                if url.isFileURL {
                    // Another file must not replace an import that is running.
                    guard openedPackage == nil else { return }
                    pendingReviewDeckId = nil
                    wordSheet = nil
                    openedPackage = url
                    return
                }
                switch AppLink(url: url) {
                case .word(let link): wordSheet = .word(link)
                case .wordSettings: wordSheet = .settings
                // The widget's "All Decks" is not a deck that can be studied.
                case .review(deckID: 0): tab = .study
                case .review(let deckID): pendingReviewDeckId = DeckID(deckID)
                case nil: break
                }
            }
            .onChange(of: openedPackage) {
                // iOS copies AirDropped files here, and nothing else removes them.
                guard openedPackage == nil else { return }
                try? FileManager.default.removeItem(at: .documentsDirectory.appending(path: "Inbox"))
            }
            .sheet(item: $wordSheet) { spotlightSheet($0) }
            .themedRoot()
            .environment(\.appFont, appFont)
            .onChange(of: appFont) { appFont.applyToNavigationBars() }
    }

    private func spotlightSheet(_ destination: WordSpotlightSheet) -> some View {
        NavigationStack {
            Group {
                switch destination {
                case .settings: WordSpotlightSettingsView()
                case .word(let link): WordSpotlightDetailView(link: link)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { wordSheet = nil }
                        .accessibilityIdentifier("wordSpotlight.dismiss")
                }
            }
        }
    }

    @ViewBuilder
    private var routed: some View {
        if let startupError = AmgiRoot.startupError {
            StartupErrorView(message: startupError)
        } else if onboardingCompleted {
            main
        } else {
            OnboardingView()
        }
    }

    private func refreshIfDayRolledOver() {
        let now = Date()
        guard AnkiDay.shouldRefreshOnResume(
            lastLoad: lastLoad, now: now,
            rolloverHour: WidgetSnapshotStore.read(deckId: 0)?.forecast?.rolloverHour
        ) else { return }
        lastLoad = now
        store.invalidateAll()
    }

    private var main: some View {
        MainTabView(
            selection: $tab,
            onImport: { showImport = true },
            onSelectStudyDeck: { pendingReviewDeckId = $0 }
        )
        .preparesFirstCard()
        .messageAlert(L("Couldn't switch profile"), message: $accountStore.switchFailure)
        .syncFlow()
        .deckImport(isPresented: $showImport)
        .packageImport($openedPackage)
        .fullScreenCover(item: $pendingReviewDeckId) { deckId in
            ReviewView(deckId: deckId) {
                pendingReviewDeckId = nil
                store.invalidateAll()
            }
        }
        .environment(\.lookupPopup, ReaderLookupPopup())
        .environment(\.dictionarySettings, ReaderDictionarySettings())
        .templateCardPreview()
    }
}

private enum WordSpotlightSheet: Hashable, Identifiable {
    case settings
    case word(WordSpotlightLink)

    var id: Self { self }
}
