//
//  DeckListView.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

package import SwiftUI
package import AppCore
import AppShared
import UI
import Theme
import AnkiKit
import AnkiClients
import Dependencies
import Sharing
import BrowseFeature

package struct DeckListView: View {
    private let onSwitchProfile: (AmgiAccount) async -> Void
    private let onSync: () -> Void
    private let onImport: () -> Void
    private let onSolvedQuestions: () -> Void
    @Environment(\.palette) private var palette
    @Dependency(\.collectionStore) private var store
    @State private var model: DeckListModel
    @State private var showCreateSheet = false
    @State private var showBrowse = false
    @State private var showCustomStudy = false
    @State private var showExam = false
    @State private var showNextQuestions = false
    @State private var showTodayDecks = false
    @State private var renameTarget: DeckRowViewData?
    @State private var pendingDeck: DeckInfo?
    @State private var accounts = AccountStore.shared
    @Shared(.dailyGoal) private var dailyGoal
    @Shared(.showProfileInToolbar) private var showProfileInToolbar

    package init(
        onSwitchProfile: @escaping (AmgiAccount) async -> Void,
        onSync: @escaping () -> Void,
        onImport: @escaping () -> Void,
        onSolvedQuestions: @escaping () -> Void
    ) {
        self.onSwitchProfile = onSwitchProfile
        self.onSync = onSync
        self.onImport = onImport
        self.onSolvedQuestions = onSolvedQuestions
        _model = State(initialValue: DeckListModel())
    }

    /// Preview / test seam — internal so the model stays module-private.
    init(
        model: DeckListModel,
        onSwitchProfile: @escaping (AmgiAccount) async -> Void = { _ in },
        onSync: @escaping () -> Void = {},
        onImport: @escaping () -> Void = {},
        onSolvedQuestions: @escaping () -> Void = {}
    ) {
        self.onSwitchProfile = onSwitchProfile
        self.onSync = onSync
        self.onImport = onImport
        self.onSolvedQuestions = onSolvedQuestions
        _model = State(initialValue: model)
    }

    package var body: some View {
        LibraryListContent(
            state: model.state,
            selectedDeckID: pendingDeck?.id.rawValue,
            exam: model.exam,
            onRefresh: { await model.load() },
            onStartReview: { pendingDeck = model.firstReviewableDeck() },
            onTapDeck: { row in pendingDeck = model.deck(DeckID(row.id)) },
            onDeleteDeck: { rawID in await model.delete(DeckID(rawID)) },
            onRenameDeck: { row in renameTarget = row },
            onCreateDeck: { showCreateSheet = true },
            onCustomStudy: { showCustomStudy = true },
            onExam: { showExam = true },
            onSolvedQuestions: onSolvedQuestions,
            onNextQuestions: { showNextQuestions = true }
        )
        .equatable()
        .environment(\.dailyGoal, dailyGoal)
        .navigationTitle(L("Library"))
        .navigationDestination(item: $pendingDeck) { deck in
            DeckDetailView(deck: deck)
        }
        #if canImport(UIKit)
        .navigationDestination(isPresented: $showBrowse) {
            BrowseView()
        }
        #endif
        .toolbar { toolbarContent }
        .sheet(isPresented: $showCreateSheet) {
            TextPromptSheet(
                title: L("New Deck"),
                placeholder: L("Deck name, use :: for subdecks"),
                confirmLabel: L("Create"),
                errorTitle: L("Couldn't create deck"),
                onConfirm: model.create
            )
        }
        .sheet(isPresented: $showCustomStudy) { CustomStudySheet(deck: nil) }
        .sheet(isPresented: $showExam) {
            ExamPlanSheet { Task { await model.loadExam() } }
        }
        .sheet(isPresented: $showNextQuestions) { QuestionListSheet(search: "", onlyStarted: true) }
        .sheet(isPresented: $showTodayDecks) { TodayDecksSheet() }
        .sheet(item: $renameTarget) { row in
            TextPromptSheet(
                title: L("Rename Deck"),
                placeholder: L("Deck name"),
                text: row.fullName,
                confirmLabel: L("Save"),
                errorTitle: L("Couldn't rename deck"),
                onConfirm: { await model.rename(DeckID(row.id), to: $0) }
            )
        }
        .messageAlert(L("Couldn't delete the deck"), message: $model.deleteError)
        .task(id: store.generation) { await model.load() }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if showsProfilePicker {
            ToolbarItem(placement: .navigation) {
                ProfilePickerMenu(onSwitch: onSwitchProfile)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button(L("Sync"), systemImage: "arrow.triangle.2.circlepath", action: onSync)
                .keyboardShortcut("r", modifiers: .command)
                .tint(palette.textPrimary)
        }
        ToolbarItem(placement: .primaryAction) {
            Button(L("New Deck"), systemImage: "plus") {
                showCreateSheet = true
            }
            .keyboardShortcut("n", modifiers: .command)
            .tint(palette.textPrimary)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button {
                    showTodayDecks = true
                } label: {
                    Label(L("Decks for Today"), systemImage: "slider.horizontal.3")
                }
                #if canImport(UIKit)
                Button {
                    showBrowse = true
                } label: {
                    Label(L("Browse Notes"), systemImage: "doc.text")
                }
                #endif
                Button(action: onImport) {
                    Label(L("Import Deck…"), systemImage: "square.and.arrow.down")
                }
            } label: {
                Label(L("More"), systemImage: "ellipsis")
            }
            .tint(palette.textPrimary)
        }
    }

    private var showsProfilePicker: Bool {
        showProfileInToolbar && accounts.accounts.count > 1
    }
}
