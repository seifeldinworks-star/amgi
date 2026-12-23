//
//  StudyLandingView.swift
//  ReaderFeature
//
//  Created by Vladimir Gusev on 15.05.2026.
//

package import SwiftUI
import AppShared
import UI
package import AnkiKit
import Dependencies

/// Study tab container. Holds a `StudyLandingModel` that loads the deck tree
/// and maps it to `StudyLandingContent.State`; forwards navigation callbacks
/// to the parent (`RootView`).
package struct StudyLandingView<Session: View>: View {
    /// Called when the user taps a deck row or "Begin Session".
    /// Sets `pendingReviewDeckId` on RootView to trigger the
    /// existing fullscreen cover.
    let onSelectDeck: (DeckID) -> Void
    /// The session of the day, which needs the medical statistics.
    let session: Session

    package init(onSelectDeck: @escaping (DeckID) -> Void, @ViewBuilder session: () -> Session) {
        self.onSelectDeck = onSelectDeck
        self.session = session()
    }

    @Dependency(\.collectionStore) private var store
    @State private var model = StudyLandingModel()

    package var body: some View {
        StudyLandingContent(
            state: model.contentState,
            session: AnyView(session),
            onBeginSession: beginSession,
            onSelectDeck: { id in onSelectDeck(DeckID(id)) },
            onRefresh: { await model.load() }
        )
        .toolbarVisibility(.hidden, for: .navigationBar)
        // Keyed on the store's generation: any Invalidation re-runs the
        // load; `.task` cancels itself on disappear.
        .task(id: store.generation) { await model.load() }
    }

    private func beginSession() {
        // Pick the first deck with due cards (sorted desc by totalDue already).
        guard case .loaded(_, let decks) = model.contentState,
              let first = decks.first else { return }
        onSelectDeck(DeckID(first.id))
    }
}
