//
//  ReviewContent.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import QuickLook
import SwiftUI
import AmgiCardWeb
import Theme
import UI
import AppCore
import AppShared
import AnkiClients
import AnkiKit
import Dependencies
import BrowseFeature
import TemplatesFeature
import Sharing
import ReviewCore
import SwiftUINavigation

// MARK: - Content

/// Pure render surface for a review session: the card/finished views,
/// toolbar, and edit/lookup sheets. Takes the session read-only plus pref
/// values and sheet bindings — no lifecycle, so a `#Preview` renders it
/// with a stub session and no backend.
struct ReviewContent: View {
    let session: ReviewSession
    let showRemainingDays: Bool
    let autoMatchCardBackground: Bool
    let openLinksExternally: Bool
    let cardContentAlignment: CardWebViewContentAlignment
    let tapLookup: Bool
    let showNextReviewTime: Bool
    @Binding var destination: ReviewDestination?
    let onDismiss: () -> Void

    @Environment(\.palette) private var palette
    /// Supplied by the app root — see `EnvironmentValues.lookupPopup`. Keeping
    /// the popup itself out of this target is what keeps it off the Cxx chain.
    @Environment(\.lookupPopup) private var lookupPopup
    @State private var cardActions = CardContextMenuModel()
    @State private var confirmDeleteNote = false
    @State private var lookupHighlight = LookupHighlight()
    @State private var showRenderModeSheet = false
    @State private var isCardMenuOpen = false
    @Environment(\.scenePhase) private var scenePhase

    private var lookup: (query: String, sentence: String?)? {
        guard case .lookup(let query, let sentence) = destination else { return nil }
        return (query, sentence)
    }

    private var keyboardActive: Bool {
        destination == nil && !confirmDeleteNote
    }

    /// Something other than the card has the user's attention.
    private var isCardCovered: Bool {
        !keyboardActive || showRenderModeSheet || isCardMenuOpen || cardActions.isPresenting || scenePhase != .active
            || session.failure != nil
    }

    private var matchesCard: Bool {
        guard autoMatchCardBackground, session.startError == nil, !session.isFinished,
              session.currentCardId != nil, case .html = session.resolvedMode else { return false }
        return session.cardChromeColor != .clear
    }

    private var chromeForeground: Color? {
        matchesCard ? (session.cardChromeIsDark ? .white : .black) : nil
    }

    /// Progress through the session, and the time on this card for decks that
    /// ask for it.
    @ViewBuilder
    private var statusRow: some View {
        let showsTimer = session.deckOptions.showTimer && session.currentCardId != nil && !session.isFinished
        if session.startError == nil, showRemainingDays || showsTimer {
            HStack(spacing: AmgiSpacing.md) {
                if showRemainingDays {
                    ReviewProgressBar(session: session)
                } else {
                    Spacer()
                }
                if showsTimer {
                    ReviewTimer(session: session)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, AmgiSpacing.xs)
            .environment(\.reviewChromeForeground, chromeForeground)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                #if !canImport(UIKit)
                macChrome
                #endif

                statusRow

                if session.startError == nil, session.currentCardId != nil, !session.isFinished,
                   !session.topic.isEmpty {
                    CardTopicBar(topic: session.topic, showsSystem: session.showAnswer)
                        .environment(\.reviewChromeForeground, chromeForeground)
                }

                if let startError = session.startError {
                    ReviewStartFailureView(message: startError) { session.start() }
                } else if session.isFinished {
                    ReviewFinishedView(session: session, onDone: onDismiss)
                } else {
                    ReviewCardArea(
                        session: session,
                        openLinksExternally: openLinksExternally,
                        cardContentAlignment: cardContentAlignment,
                        tapLookup: tapLookup,
                        showNextReviewTime: showNextReviewTime,
                        lookupHighlight: lookupHighlight,
                        shortcutsEnabled: keyboardActive,
                        destination: $destination,
                        showRenderModeSheet: $showRenderModeSheet
                    )
                }
            }
            .background(matchesCard ? session.cardChromeColor : palette.background)
            .onChange(of: isCardCovered, initial: true) { _, covered in
                session.isAutoAdvanceHeld = covered
            }
            .reviewHaptics(session: session)
            .navigationBarTitleDisplayMode(.inline)
            #if canImport(UIKit)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(chromeForeground ?? palette.textPrimary)
                    }
                    .accessibilityLabel(L("Close"))
                }
                ToolbarItem(placement: .principal) {
                    ReviewDeckTitle(session: session)
                }
                if showRemainingDays {
                    ToolbarItem(placement: .topBarTrailing) {
                        ReviewPositionCounter(session: session)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ReviewUndoButton(session: session, shortcutEnabled: keyboardActive)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    CardActionsMenu(
                        session: session,
                        cardActions: cardActions,
                        destination: $destination,
                        confirmDeleteNote: $confirmDeleteNote,
                        showRenderModeSheet: $showRenderModeSheet,
                        isOpen: $isCardMenuOpen
                    )
                }
            }
            #endif
            .cardActionPresentations(
                model: cardActions,
                cardId: session.currentCardId,
                noteId: session.currentNote?.id,
                confirmDeleteNote: $confirmDeleteNote,
                onAction: { session.respondToCardAction($0) }
            )
            #if canImport(UIKit)
            .cardChromeToolbar(session: session, foreground: chromeForeground)
            #endif
            .quickLookPreview($destination.image)
            .sheet(item: $destination.editNote) { note in
                NoteEditingDestinationView(note: note, embedInNavigationStack: true) {
                    Task { await session.refreshAfterEdit() }
                }
            }
            .sheet(item: $destination.editTemplate) { target in
                NavigationStack {
                    TemplateEditorView(
                        notetypeId: target.notetypeId,
                        initialTemplateIndex: target.ordinal,
                        mode: .currentCard,
                        onSaved: { await session.refreshAfterEdit() }
                    )
                }
            }
            .sheet(isPresented: Binding($destination.lookup), onDismiss: { lookupHighlight.clear() }) {
                if let lookupPopup {
                    lookupPopup.popup(
                        query: lookup?.query ?? "",
                        sentence: lookup?.sentence,
                        onMatched: { lookupHighlight.show(matched: $0) },
                        onDismiss: { destination = nil }
                    )
                }
            }
        }
    }

    #if !canImport(UIKit)
    @ViewBuilder
    private var macChrome: some View {
        HStack(spacing: 12) {
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .accessibilityLabel(L("Close"))

            Spacer()
            ReviewDeckTitle(session: session)
            Spacer()

            if showRemainingDays {
                ReviewPositionCounter(session: session)
            }
            ReviewUndoButton(session: session, shortcutEnabled: keyboardActive)
            CardActionsMenu(
                session: session,
                cardActions: cardActions,
                destination: $destination,
                confirmDeleteNote: $confirmDeleteNote,
                showRenderModeSheet: $showRenderModeSheet,
                isOpen: $isCardMenuOpen
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surface)

        Divider()
    }
    #endif
}

// MARK: - Toolbar chrome

extension EnvironmentValues {
    @Entry var reviewChromeForeground: Color? = nil
}

private struct CardChromeToolbar: ViewModifier {
    let session: ReviewSession
    /// Nil when the chrome keeps the app's own colours.
    let foreground: Color?

    func body(content: Content) -> some View {
        let enabled = foreground != nil
        content
            .environment(\.reviewChromeForeground, foreground)
            .toolbarBackground(
                enabled ? session.cardChromeColor : Color.clear,
                for: .navigationBar
            )
            .toolbarBackground(
                enabled ? .visible : .automatic,
                for: .navigationBar
            )
            .toolbarColorScheme(
                enabled ? (session.cardChromeIsDark ? .dark : .light) : nil,
                for: .navigationBar
            )
    }
}

private struct ReviewHaptics: ViewModifier {
    let session: ReviewSession

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: session.answerTapCount) { _, _ in
                session.tappedRating == .again
                    ? .impact(weight: .medium)
                    : .impact(weight: .light)
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: session.undoneCount)
            .sensoryFeedback(trigger: session.isFinished) { _, finished in
                finished ? .success : nil
            }
            // A take-out gets its own quiet channel — `.selection`, distinct
            // from the answer's impact and undo's soft impact. Arrival only:
            // the caption leaving on its own must not buzz again.
            .sensoryFeedback(trigger: session.studyNotice) { _, notice in
                notice != nil ? .selection : nil
            }
    }
}

/// Acknowledgment for a re-queue: a brief caption just above the buttons it is
/// applied to, never over them, with nothing to tap — there is nothing to
/// undo here, since a suspended card comes back through the collection's undo
/// history rather than from this screen.
private struct ReviewStudyNoticeOverlay: ViewModifier {
    let notice: ReviewSession.StudyNotice?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                ZStack {
                    if let notice {
                        ReviewStudyNotice(message: notice.caption)
                            .transition(AmgiMotion.slide(from: .bottom))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .alignmentGuide(.top) { $0[.bottom] }
            }
            // Momentum, as with the sync toast: it arrives from off-screen, so a
            // little overshoot reads as thrown up from the edge.
            .animation(AmgiMotion.momentum, value: notice)
    }
}

private struct ReviewStudyNotice: View {
    let message: String

    @Environment(\.palette) private var palette

    var body: some View {
        Text(message)
            .amgiFont(.body)
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, AmgiSpacing.lg)
            .padding(.vertical, AmgiSpacing.sm)
            .amgiMaterial(.light, in: Capsule())
            .amgiMaterialElevation(Capsule(), radius: AmgiRadius.small, y: 2, opacity: 0.12)
            .padding(.bottom, AmgiSpacing.md)
    }
}

private extension View {
    func cardChromeToolbar(session: ReviewSession, foreground: Color?) -> some View {
        modifier(CardChromeToolbar(session: session, foreground: foreground))
    }

    func reviewHaptics(session: ReviewSession) -> some View {
        modifier(ReviewHaptics(session: session))
    }
}

extension View {
    func reviewStudyNotice(_ notice: ReviewSession.StudyNotice?) -> some View {
        modifier(ReviewStudyNoticeOverlay(notice: notice))
    }
}

private extension ReviewSession {
    /// One rule for every card-menu action: whatever reports `shouldAdvance`
    /// took a card out of study, so the session re-queues. Flag and mark report
    /// `false` and leave the card in front of the user.
    func respondToCardAction(_ shouldAdvance: Bool) {
        guard shouldAdvance else { return }
        requeueAfterCardRemoval()
    }
}

private extension ReviewSession.StudyNotice {
    /// The notice in words. A count is the number of cards the deck no longer
    /// yields, and is never below one.
    var caption: String {
        switch kind {
        case .takenOutOfStudy(1): L("Card taken out of study")
        case .takenOutOfStudy(let count): L("\(count) cards taken out of study")
        case .questionTimeUp: L("Time's up for the question")
        case .answerTimeUp: L("Time's up for the answer")
        case .autoAdvanceOn: L("Auto advance on")
        case .autoAdvanceOff: L("Auto advance off")
        case .autoAdvanceHasNoTimes: L("Set the auto advance times in this deck's options first")
        }
    }
}

// MARK: - Toolbar items

private struct ReviewDeckTitle: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        Text(session.deckName)
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(chromeForeground ?? palette.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

private struct ReviewPositionCounter: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        let position = session.cardPosition
        let total = max(session.sessionTotal, 1)
        Text("\(position)/\(total)")
            .amgiFont(.caption)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(chromeForeground ?? palette.textSecondary)
            .contentTransition(.numericText())
            .animation(AmgiMotion.quick, value: position)
            .accessibilityLabel(L("Card \(position) of \(total)"))
    }
}

private struct ReviewUndoButton: View {
    let session: ReviewSession
    let shortcutEnabled: Bool

    var body: some View {
        Button {
            session.undo()
        } label: {
            Image(systemName: "arrow.uturn.backward")
        }
        .disabled(!session.canUndo)
        .keyboardShortcut(shortcutEnabled ? KeyboardShortcut("z", modifiers: .command) : nil)
        .accessibilityLabel(L("Undo"))
    }
}

// MARK: - Card actions

private struct CardActionsMenu: View {
    let session: ReviewSession
    let cardActions: CardContextMenuModel
    @Binding var destination: ReviewDestination?
    @Binding var confirmDeleteNote: Bool
    @Binding var showRenderModeSheet: Bool
    /// Its actions are for the card it was opened on, so no card may turn
    /// underneath it.
    @Binding var isOpen: Bool

    @Shared(.showVoiceBar) private var showVoiceBar
    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        Menu {
            if let cardId = session.currentCardId {
                CardFlagPicker(
                    model: cardActions,
                    cardId: cardId,
                    onAction: { session.respondToCardAction($0) }
                )
            }

            Section {
                Button {
                    destination = session.currentNote.map(ReviewDestination.editNote)
                } label: {
                    Label(L("Edit Note"), systemImage: "pencil")
                }
                .disabled(session.currentNote == nil)

                Button {
                    destination = session.currentTemplateTarget.map(ReviewDestination.editTemplate)
                } label: {
                    Label(L("Edit Template"), systemImage: "square.and.pencil")
                }
                .disabled(session.currentTemplateTarget == nil)

                Button {
                    // Empty initial query opens the popup focused for typing.
                    // Future enhancement: forward CardWebView text-selection so
                    // the query is pre-populated.
                    destination = .lookup("")
                } label: {
                    Label(L("Look Up"), systemImage: "character.book.closed")
                }

                Button {
                    showRenderModeSheet = true
                } label: {
                    Label(L("Text Size & Rendering"), systemImage: "textformat.size")
                }

                Button {
                    if session.isAudioPlaying {
                        session.bumpStopAudioRequest()
                    } else {
                        session.bumpReplayRequest()
                    }
                } label: {
                    Label(
                        session.isAudioPlaying ? L("Stop Audio") : L("Replay Audio"),
                        systemImage: session.isAudioPlaying ? "pause.circle" : "play.circle"
                    )
                }
                .disabled(session.currentNote == nil)

                Toggle(isOn: Binding($showVoiceBar)) {
                    Label(L("Record My Voice"), systemImage: "mic")
                }

                Toggle(isOn: Binding(
                    get: { session.isAutoAdvancing },
                    set: { _ in session.toggleAutoAdvance() }
                )) {
                    Label(L("Auto Advance"), systemImage: "forward")
                }
            }

            if let cardId = session.currentCardId {
                CardActionSections(
                    model: cardActions,
                    cardId: cardId,
                    noteId: session.currentNote?.id,
                    confirmDeleteNote: $confirmDeleteNote,
                    onAction: { session.respondToCardAction($0) }
                )
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(
                    cardActions.currentFlag == 0
                        ? (chromeForeground ?? palette.textPrimary)
                        : CardFlag.color(cardActions.currentFlag)
                )
        }
        .menuStyle(.button)
        .tint(palette.textPrimary)
        .buttonStyle(OpenMenuStyle(isOpen: $isOpen))
        .accessibilityLabel(L("Card actions"))
    }
}

/// A menu's button counts as pressed for as long as the menu is up; menu
/// content gets no appear or disappear of its own to go by.
private struct OpenMenuStyle: ButtonStyle {
    @Binding var isOpen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in isOpen = pressed }
    }
}

// MARK: - Progress

private struct ReviewProgressBar: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        let fraction = min(max(session.progressFraction, 0), 1)
        GeometryReader { bar in
            Capsule()
                .fill(chromeForeground?.opacity(0.2) ?? palette.separator)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(palette.fill(.accent))
                        .frame(width: fraction > 0 ? max(bar.size.height, bar.size.width * fraction) : 0)
                }
        }
        .frame(height: 12)
        .animation(AmgiMotion.standard, value: fraction)
    }
}

/// The time on this card, for decks that ask for it.
private struct ReviewTimer: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        // Counted from the card's own start, so each tick lands on a new second.
        let start = Date.now - TimeInterval(session.timeOnCard.components.seconds)
        TimelineView(.periodic(from: start, by: 1)) { _ in
            let time = session.timeOnCard
            Text(time, format: .time(pattern: .minuteSecond))
                .amgiFont(.caption)
                .monospacedDigit()
                .foregroundStyle(
                    session.isTimerRunning || session.showAnswer
                        ? (chromeForeground ?? palette.textSecondary)
                        : palette.danger
                )
                .accessibilityLabel(L("Time on this card"))
                .accessibilityValue(Text(time, format: .units(width: .wide)))
        }
    }
}

// MARK: - Terminal states

private struct ReviewStartFailureView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(L("Couldn't Start Reviewing"), systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button(L("Try Again"), action: onRetry)
                .buttonStyle(AmgiPrimaryButtonStyle())
        }
    }
}

private struct ReviewFinishedView: View {
    let session: ReviewSession
    let onDone: () -> Void

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 96
    @State private var celebrates = false

    var body: some View {
        let stats = session.sessionStats
        VStack(spacing: AmgiSpacing.lg) {
            Spacer()
            Image(systemName: stats.reviewed > 0 ? "trophy.fill" : "checkmark.circle.fill")
                .font(.system(size: glyphSize))
                .foregroundStyle(stats.reviewed > 0 ? palette.warning : palette.positive)
                .symbolEffect(.bounce, value: celebrates)
                .accessibilityHidden(true)   // "Congratulations!" below says it
            Text("Congratulations!", bundle: .module)
                .amgiFont(.displayHero)
                .foregroundStyle(palette.textPrimary)
            Text("You've reviewed \(stats.reviewed) cards", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            if stats.reviewed > 0 {
                HStack(spacing: AmgiSpacing.md) {
                    tile(L("Cards"), stats.reviewed.formatted(), palette.fill(.info))
                    tile(L("Accuracy"), stats.accuracy.formatted(.percent.precision(.fractionLength(0))), palette.fill(.positive))
                    tile(
                        L("Time"),
                        Duration.milliseconds(stats.totalTimeMs).formatted(.time(pattern: .minuteSecond)),
                        palette.fill(.mature)
                    )
                }
                .padding(.horizontal)
            }
            Spacer()
            Button(action: onDone) {
                Text("Done", bundle: .module).frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiPrimaryButtonStyle())
            .controlSize(.large)
            .padding()
            .reviewStudyNotice(session.studyNotice)
        }
        .background {
            if stats.reviewed > 0 { Confetti(colors: palette.deckColors) }
        }
        .onAppear { celebrates = true }
    }

    private func tile(_ label: String, _ value: String, _ color: Color) -> some View {
        AmgiCard(
            background: .filled(color),
            contentInsets: EdgeInsets(
                top: AmgiSpacing.md, leading: AmgiSpacing.xs, bottom: AmgiSpacing.md, trailing: AmgiSpacing.xs
            )
        ) {
            VStack(spacing: AmgiSpacing.xxs) {
                Text(value).amgiFont(.cardTitle, .monospacedDigits)
                Text(label).amgiFont(.captionBold)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(palette.label(on: color))
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Question") {
    ReviewContent(
        session: .preview(showAnswer: false),
        showRemainingDays: true,
        autoMatchCardBackground: false,
        openLinksExternally: true,
        cardContentAlignment: .center,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}

#Preview("Answer") {
    ReviewContent(
        session: .preview(showAnswer: true),
        showRemainingDays: true,
        autoMatchCardBackground: false,
        openLinksExternally: true,
        cardContentAlignment: .center,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}

#Preview("Finished") {
    ReviewContent(
        session: .preview(isFinished: true),
        showRemainingDays: true,
        autoMatchCardBackground: false,
        openLinksExternally: true,
        cardContentAlignment: .center,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}
#endif
