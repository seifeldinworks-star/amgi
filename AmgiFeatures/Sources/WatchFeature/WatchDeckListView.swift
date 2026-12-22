//
//  WatchDeckListView.swift
//  WatchFeature
//
//  Created by Leaf Eriksen on 17.07.2026.
//

import AnkiKit
import SwiftUI
import Theme

struct WatchDeckListView: View {
    @State private var model = WatchDeckListModel()

    var body: some View {
        Group {
            switch model.state {
            case .loading:
                ProgressView()
            case .failed:
                ContentUnavailableView {
                    Label(L("Couldn't Load Decks"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text("The collection couldn't be read.", bundle: .module)
                } actions: {
                    Button(L("Try Again")) { Task { await model.load() } }
                }
            case .loaded(let loaded) where loaded.isEmpty:
                ContentUnavailableView {
                    Label(L("No Decks"), systemImage: "rectangle.stack")
                } description: {
                    Text("Sync to bring your decks over from iPhone.", bundle: .module)
                } actions: {
                    Button(L("Sync")) { Task { await model.sync() } }
                        .disabled(model.isSyncing)
                }
            case .loaded:
                List {
                    ForEach(model.rows) { row in
                        WatchDeckRow(row: row) { model.toggle(row.id) }
                    }
                }
                .refreshable {
                    await model.load()
                }
            }
        }
        .navigationTitle(L("Decks"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    WatchStatsView()
                } label: {
                    Image(systemName: "chart.bar.fill")
                        .accessibilityLabel(L("Stats"))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.destination = .syncMenu
                } label: {
                    if model.isSyncing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .accessibilityLabel(model.isSyncing ? L("Syncing") : L("Sync"))
                .disabled(model.isSyncing || model.isLoading)
            }
        }
        .alert(L("Sync Failed"), isPresented: Binding(
            get: { model.syncError != nil },
            set: { if !$0 { model.syncError = nil } }
        )) {
            Button(L("Try Again")) { Task { await model.sync() } }
            Button(L("Switch Account")) { model.destination = .login }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(model.syncError ?? "")
        }
        .confirmationDialog(
            L("Replace the decks on this watch?"),
            isPresented: $model.confirmsReplacing,
            titleVisibility: .visible
        ) {
            Button(L("Replace"), role: .destructive) {
                Task { await model.replaceWithServer() }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("The watch and the server no longer match. Reviews made only on this watch will be lost.", bundle: .module)
        }
        .sheet(item: $model.destination) { target in
            switch target {
            case .syncMenu:
                // WatchOS sheet: minimal actions
                VStack {
                    Button(L("Sync")) {
                        model.destination = nil
                        Task { await model.sync() }
                    }
                    Button(L("Switch Account")) {
                        model.destination = .login
                    }
                }
                .padding()
            case .login:
                WatchLoginView(onLoginSuccess: {
                    model.destination = nil
                    Task { await model.sync() }
                })
            }
        }
        .task {
            await model.load()
        }
    }
}

private struct WatchDeckRow: View {
    let row: WatchDeckListModel.Row
    let onToggle: () -> Void
    // Indentation per depth level (modifiable to adjust layout density)
    static let indentPerLevel: CGFloat = 12
    var body: some View {
        HStack {
            // Text content is left-aligned; chevron is right-aligned for collapsible nodes
            NavigationLink(value: row.deck) {
                VStack(alignment: .leading) {
                    Text(row.name)
                        .font(.body)
                    DeckCountsView(counts: row.deck.counts)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if row.hasChildren {
                Button(action: onToggle) {
                    Image(systemName: "chevron.right")
                        .font(.headline)
                        .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                        .frame(width: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Subdecks"))
                .accessibilityValue(row.isExpanded ? L("Expanded") : L("Collapsed"))
            }
        }
        .padding(.leading, CGFloat(row.depth) * Self.indentPerLevel)
    }
}
