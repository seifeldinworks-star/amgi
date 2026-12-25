//
//  ReviewView.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import SwiftUI
import AmgiCardWeb
import Theme
import UI
import AppCore
import AppShared
import AnkiClients
package import AnkiKit
import Dependencies
import BrowseFeature
import TemplatesFeature
import Sharing
import ReviewCore
import SwiftUINavigation


/// Container: owns the `ReviewSession`, the review preferences, the sheet
/// selection state, and the session lifecycle (`start()`, audio-session
/// application, widget snapshot on disappear). Hands the session plus pref
/// values and sheet bindings to the pure `ReviewContent`, which is what the
/// `#Preview`s build with a stub session.
package struct ReviewView: View {
    let deckId: DeckID
    let onDismiss: () -> Void

    @Shared(.openLinksExternally) private var openLinksExternally

    @Shared(.cardContentAlignment) private var cardContentAlignment

    @Shared(.autoMatchCardBackground) private var autoMatchCardBackground

    @Shared(.showRemainingDays) private var showRemainingDays

    @Shared(.showNextReviewTime) private var showNextReviewTime

    @Shared(.tapLookup) private var tapLookup

    @Shared(.playAudioInSilentMode) private var playAudioInSilentMode

    @Dependency(\.collectionStore) private var store
    @State private var session: ReviewSession
    @State private var destination: ReviewDestination?
    @State private var backgroundTime = UIBackgroundTaskIdentifier.invalid
    @Environment(\.scenePhase) private var scenePhase

    package init(deckId: DeckID, onDismiss: @escaping () -> Void) {
        self.deckId = deckId
        self.onDismiss = onDismiss
        self._session = State(initialValue: ReviewSession(deckId: deckId))
    }

    package var body: some View {
        ReviewContent(
            session: session,
            showRemainingDays: showRemainingDays,
            autoMatchCardBackground: autoMatchCardBackground,
            openLinksExternally: openLinksExternally,
            cardContentAlignment: cardContentAlignment,
            tapLookup: tapLookup,
            showNextReviewTime: showNextReviewTime,
            destination: $destination,
            onDismiss: onDismiss
        )
        .task {
            ReviewAudioSession.apply(playInSilent: playAudioInSilentMode)
            session.start()
            if let year = try? await store.reviewYear().reviews.count {
                let streak = (try? await store.streak(in: year))?.days ?? 0
                session.dayRead(answers: year[0]?.total ?? 0, streak: streak)
            }
        }
        // `start()`'s failure is not here: that gets its own retry surface in
        // `ReviewContent`, because a failure is not a finished deck.
        .alert(
            session.failure?.title ?? "",
            isPresented: Binding(get: { session.failure != nil }, set: { if !$0 { session.failure = nil } }),
            presenting: session.failure
        ) { _ in
            Button(L("OK"), role: .cancel) {}
        } message: { failure in
            Text(failure.reason)
        }
        .onChange(of: playAudioInSilentMode) { _, newValue in
            ReviewAudioSession.apply(playInSilent: newValue)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background, session.sessionStats.reviewed > 0 { reportAnswers() }
        }
        // Hands-free study: the screen would lock before the card turns.
        .onChange(of: session.isAutoAdvancing && !session.isFinished) { _, advancing in
            UIApplication.shared.isIdleTimerDisabled = advancing
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            ReviewAudioSession.release()
        }
    }

    /// Many leave the app without closing the review, and may not come back
    /// today: the reminder and the widgets must know these answers now.
    private func reportAnswers() {
        endBackgroundTime()
        backgroundTime = UIApplication.shared.beginBackgroundTask(withName: "AmgiStudied") { endBackgroundTime() }
        store.invalidateAll()
        Task {
            await store.widgetsWritten()
            // Last: the root view starts one too, and only the newest is finished.
            await StudyReminder.shared.refresh()
            endBackgroundTime()
        }
    }

    private func endBackgroundTime() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }
}

private extension ReviewSession.Failure {
    var title: String {
        switch act {
        case .answer: L("Couldn't save that review")
        case .undo: L("Couldn't undo")
        // The card-menu action itself did land in the collection; what failed
        // was reading the deck back.
        case .requeue: L("Couldn't update the session")
        }
    }
}
