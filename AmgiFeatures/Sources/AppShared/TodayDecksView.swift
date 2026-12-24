//
//  TodayDecksView.swift
//  AppShared
//

import AnkiClients
import AnkiKit
import AppCore
import Dependencies
package import SwiftUI
import Theme
import UI

/// Which decks count as due today, for the settings.
package struct TodayDecksView: View {
    @Dependency(\.collectionStore) private var store
    @Environment(\.palette) private var palette
    /// Nil until it is read.
    @State private var tree: [DeckTreeNode]?
    @State private var today = TodayDecks()
    @State private var opened: Set<DeckID> = []
    @State private var hasChanged = false
    @State private var errorMessage: String?

    package init() {}

    package var body: some View {
        content
            .navigationTitle(L("Decks for Today"))
            .navigationBarTitleDisplayMode(.inline)
            .task(id: store.generation) { await load() }
            // Every screen counts again then, which is too much for each tap.
            .onDisappear {
                guard hasChanged else { return }
                hasChanged = false
                store.invalidateAll()
            }
    }

    @ViewBuilder
    private var content: some View {
        if let tree {
            AmgiList {
                Section {
                    Toggle(isOn: allDecks(tree)) { Text("All Decks", bundle: .module).amgiFont(.bodyEmphasis) }
                } footer: {
                    Text("Only the decks you leave on count as due in Library and Study. The others stay in your Library, and you can still open and study them there. A new deck starts on.", bundle: .module)
                }
                Section {
                    ForEach(rows(of: tree)) { row in
                        TodayDeckRow(row: row, hasArrows: hasSubdecks(tree), isOpen: opened.contains(row.id), isOn: isOn(row, in: tree)) {
                            opened.formSymmetricDifference([row.id])
                        }
                    }
                } footer: {
                    if hasSubdecks(tree) {
                        Text("Studying a deck always brings its subdecks. If you turn a subdeck off, only the subdecks left on count, not the cards that lie directly in the deck above them.", bundle: .module)
                    }
                }
            }
            .tint(palette.accent)
        } else if let errorMessage {
            ContentUnavailableView {
                Label(L("Couldn't Load Decks"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(errorMessage)
            } actions: {
                Button(L("Try Again")) { Task { await load() } }.buttonStyle(AmgiPrimaryButtonStyle())
            }
        } else {
            ProgressView()
        }
    }

    private func hasSubdecks(_ tree: [DeckTreeNode]) -> Bool {
        tree.contains { !$0.children.isEmpty }
    }

    private func load() async {
        do {
            let read = try await store.tree()
            today = store.todayDecks
            tree = read
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Choosing

    private func allDecks(_ tree: [DeckTreeNode]) -> Binding<Bool> {
        Binding { today.isEveryDeckOn } set: { isOn in change { $0.turnAll(on: isOn, in: tree) } }
    }

    private func isOn(_ row: TodayDeckRow.Data, in tree: [DeckTreeNode]) -> Binding<Bool> {
        Binding { row.state != .off } set: { isOn in change { $0.turn(row.id, on: isOn, in: tree) } }
    }

    private func change(_ change: (inout TodayDecks) -> Void) {
        change(&today)
        store.todayDecks = today
        hasChanged = true
    }

    private func rows(of decks: [DeckTreeNode], depth: Int = 0, isOff: Bool = false) -> [TodayDeckRow.Data] {
        decks.flatMap { deck in
            let state = isOff ? .off : today.state(of: deck)
            let row = TodayDeckRow.Data(
                deck: deck, depth: depth, state: state,
                subdecksOn: deck.children.count { today.state(of: $0) != .off }
            )
            return [row] + (opened.contains(deck.id) ? rows(of: deck.children, depth: depth + 1, isOff: state == .off) : [])
        }
    }
}

/// The same with a button to close it, for a sheet.
package struct TodayDecksSheet: View {
    @Environment(\.dismiss) private var dismiss

    package init() {}

    package var body: some View {
        NavigationStack {
            TodayDecksView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
                }
        }
    }
}

private struct TodayDeckRow: View {
    struct Data: Identifiable {
        let deck: DeckTreeNode
        let depth: Int
        let state: TodayDecks.State
        let subdecksOn: Int

        var id: DeckID { deck.id }
    }

    let row: Data
    let hasArrows: Bool
    let isOpen: Bool
    @Binding var isOn: Bool
    let onOpen: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            if !row.deck.children.isEmpty {
                Button(action: onOpen) {
                    Image(systemName: "chevron.right")
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(minWidth: 32, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isOpen ? L("Hide subdecks of \(row.deck.name)") : L("Show subdecks of \(row.deck.name)"))
            } else if hasArrows {
                // Without the space, a deck with an arrow looks like a subdeck of the one above it.
                Color.clear.frame(width: 32, height: 44)
            }
            Toggle(isOn: $isOn) {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(row.deck.name)
                        .amgiFont(.body)
                        .foregroundStyle(row.state == .off ? palette.textSecondary : palette.textPrimary)
                    Text(caption)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        .padding(.leading, CGFloat(row.depth) * AmgiSpacing.lg)
    }

    private var caption: String {
        row.state == .partly
            ? L("\(row.subdecksOn) of \(row.deck.children.count) subdecks on")
            : L("\(row.deck.counts.total) due")
    }
}

#if DEBUG
#Preview {
    withDependencies {
        $0.deckClient = .previewValue
    } operation: {
        TodayDecksSheet()
    }
}
#endif
