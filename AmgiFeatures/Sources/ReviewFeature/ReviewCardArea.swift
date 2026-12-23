//
//  ReviewCardArea.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 20.08.2026.
//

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

// MARK: - Card Area

/// The card region of the reviewer: the flip surface, and
/// the reveal/rating controls. Extracted from `ReviewContent` so that session
/// mutations it doesn't read (audio-playing toggles, toast, deck counts) skip
/// its body — otherwise every such change re-runs `CardWebView.updateUIView`
/// and its regex HTML processing. Owns the native audio player, which is only
/// relevant here.
struct ReviewCardArea: View {
    let session: ReviewSession
    let openLinksExternally: Bool
    let cardContentAlignment: CardWebViewContentAlignment
    let tapLookup: Bool
    let showNextReviewTime: Bool
    let lookupHighlight: LookupHighlight
    let shortcutsEnabled: Bool
    let cardActions: CardContextMenuModel
    @Binding var destination: ReviewDestination?
    @Binding var showRenderModeSheet: Bool

    @Environment(\.palette) private var palette
    @Shared(.dictionaryScanLength) private var dictionaryScanLength
    @Shared(.cardTextScale) private var cardTextScale
    @Shared(.plainCardsOnAppBackground) private var plainCardsOnAppBackground
    @Shared(.showVoiceBar) private var showVoiceBar
    @Shared(.usesCardGestures) private var usesCardGestures
    @Shared(.cardGestureMap) private var cardGestureMap
    @State private var nativeAudioPlayer = NativeCardAudioPlayer()
    @State private var controlsHeight: CGFloat = 0

    private var mediaFolder: URL? { session.mediaFolder }

    var body: some View {
        if session.currentCardId == nil {
            // No card prepared yet — `start()` is still in its backend round
            // trip. Rendering the normal chrome here meant an empty WKWebView
            // under a "HTML · sandboxed" label and a dead Show Answer button,
            // with nothing to say the app was working.
            preparingCard
        } else {
            cardContent
        }
    }

    private var preparingCard: some View {
        VStack(spacing: AmgiSpacing.md) {
            Spacer()
            ProgressView()
                .controlSize(.large)
            Text("Preparing cards\u{2026}", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var cardContent: some View {
        VStack(spacing: 0) {
            cardFlipRegion
            .onChange(of: session.stopAudioRequestID) { _, _ in
                if isNativeMode { nativeAudioPlayer.stop() }
            }
            .onChange(of: session.reviewStartTime) { _, _ in playNativeAudio() }
            .onChange(of: session.showAnswer) { _, shown in
                if shown { playNativeAudio() }
            }
            .onChange(of: session.replayRequestID) { _, _ in playNativeAudio(replaying: true) }
            .onChange(of: nativeAudioPlayer.isPlaying) { _, playing in
                if isNativeMode { session.updateAudioPlaying(playing) }
            }
            .onDisappear { nativeAudioPlayer.stop() }
            .sheet(isPresented: $showRenderModeSheet) { renderModeSheet }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentMargins(.bottom, controlsHeight, for: .scrollContent)
            .overlay(alignment: .bottom) {
                controls
                    .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                        controlsHeight = height
                    }
                    .reviewStudyNotice(session.studyNotice)
                    .background { controlsBackdrop }
            }
        }
        .animation(AmgiMotion.quick, value: session.showAnswer)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            if showVoiceBar {
                VoiceBar(session: session) { $showVoiceBar.withLock { $0 = false } }
            }

            if session.requiresTypedAnswerInput {
                TypedAnswerField(session: session)
            }

            if session.showAnswer {
                answerButtons
            } else {
                Button {
                    session.revealAnswer()
                } label: {
                    Text("Show Answer", bundle: .module)
                        .amgiFont(.bodyEmphasis)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(AmgiFilledButtonStyle())
                .keyboardShortcut(keyboardActive ? KeyboardShortcut(.space, modifiers: []) : nil)
                .padding()
            }
        }
    }

    /// Ends the card cleanly above the buttons, in the card's own colour.
    private var controlsBackdrop: some View {
        let color = isNativeMode || session.cardChromeColor == .clear ? palette.background : session.cardChromeColor
        return VStack(spacing: 0) {
            LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom)
                .frame(height: AmgiSpacing.lg)
            color
        }
        .padding(.top, -AmgiSpacing.lg)
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(false)
    }

    private var isNativeMode: Bool {
        if case .native = session.resolvedMode { return true }
        return false
    }

    private var keyboardActive: Bool {
        shortcutsEnabled && !showRenderModeSheet && !session.requiresTypedAnswerInput
    }

    /// The reveal region. Native cards get the 3D flip (pure SwiftUI, crisp);
    /// WebView cards swap sides without rotation, because 3D-rotating a live
    /// `WKWebView` rasterizes to a blurred frame mid-flip.
    @ViewBuilder
    private var cardFlipRegion: some View {
        if isNativeMode {
            FlipContainer(showBack: session.showAnswer) { isBack in
                cardSurface(isBack: isBack)
            }
        } else {
            cardSurface(isBack: session.showAnswer)
        }
    }

    private var renderModeSheet: some View {
        RenderModeSheet(
            explainer: renderModeExplainer,
            template: session.currentTemplateTarget,
            templateName: session.templateName,
            onChanged: { session.reresolveCurrentCard() }
        )
    }

    private var renderModeExplainer: String {
        switch session.resolvedMode {
        case .native:
            return L("shown with the built-in renderer.")
        case .html:
            let prefs = currentRenderEnginePreferences(
                mid: session.currentNote?.mid,
                ord: Int(session.currentCardOrdinal)
            )
            if (prefs.override ?? prefs.global) == .alwaysHTML {
                return L("shown with its own template, because you chose that below.")
            }
            return L("shown with its own template, because it uses formatting the built-in renderer can't show.")
        }
    }

    @ViewBuilder
    private func cardSurface(isBack: Bool) -> some View {
        switch session.resolvedMode {
        case .native(let front, let back):
            NativeCardView(
                content: isBack ? back : front,
                isAnswerSide: isBack,
                mediaFolder: mediaFolder,
                textScale: cardTextScale,
                alignment: cardContentAlignment,
                onImage: { handle(.image($0)) },
                onReplay: (isBack ? back : front).audioFiles.isEmpty ? nil : { session.bumpReplayRequest() },
                gestures: gestures,
                bottomInset: controlsHeight,
                onGesture: perform
            )
        case .html:
            VStack(spacing: 0) {
                CardWebView(
                    html: isBack ? session.backHTML : session.frontHTML,
                    cardCSS: session.cardCSS,
                    autoplayEnabled: !session.deckOptions.disableAutoplay,
                    isAnswerSide: isBack,
                    cardOrdinal: session.currentCardOrdinal,
                    replayRequestID: session.replayRequestID,
                    stopAudioRequestID: session.stopAudioRequestID,
                    replayMode: replayMode(isBack: isBack),
                    answerRepeatsFront: session.answerRepeatsFront,
                    openLinksExternally: openLinksExternally,
                    lookupPopupEnabled: canLookUp,
                    dictionaryScanLength: dictionaryScanLength,
                    lookupHighlight: lookupHighlight,
                    contentAlignment: cardContentAlignment,
                    bottomContentInset: controlsHeight,
                    textScale: cardTextScale,
                    plainCardsOnAppBackground: plainCardsOnAppBackground,
                    gestures: gestures,
                    onEvent: handle
                )
            }
        }
    }

    /// Not while the typed-answer input is up: the dictionary would hand over
    /// the answer to be typed.
    private var canLookUp: Bool { tapLookup && !session.requiresTypedAnswerInput }

    private func handle(_ event: CardWebEvent) {
        switch event {
        case .audioPlaying(let playing): session.updateAudioPlaying(playing)
        case .background(let color, let isDark): session.updateCardChrome(color: color, isDark: isDark)
        case .lookup(let word, let sentence): if canLookUp { destination = .lookup(word, sentence: sentence) }
        case .image(let url): if let file = CardPicture.file(for: url, in: mediaFolder) { destination = .image(file) }
        case .showAnswer: session.revealAnswer()
        case .gesture(let gesture): perform(gesture)
        }
    }

    private var gestures: Set<CardGesture> {
        usesCardGestures ? Set(CardGesture.allCases.filter { cardGestureMap[$0] != .nothing }) : []
    }

    private func perform(_ gesture: CardGesture) {
        // Held while anything is in front of the card.
        guard !session.isAutoAdvanceHeld, session.isSideSettled else { return }
        switch cardGestureMap[gesture] {
        case .nothing: break
        case .showAnswer: session.revealAnswer()
        case .again: session.rateByGesture(.again)
        case .hard: session.rateByGesture(.hard)
        case .good: session.rateByGesture(.good)
        case .easy: session.rateByGesture(.easy)
        case .undo: session.undo()
        case .replayAudio: session.bumpReplayRequest()
        case .editNote: destination = session.currentNote.map(ReviewDestination.editNote)
        case .cardInfo: cardActions.infoCard = session.currentCardId
        case .bury: session.buryCurrentCard()
        case .suspend: session.suspendCurrentCard()
        }
    }

    private func replayMode(isBack: Bool) -> CardWebViewReplayMode {
        guard isBack else { return .question }
        return session.deckOptions.skipQuestionWhenReplayingAnswer ? .answerOnly : .answerWithQuestion
    }

    private func playNativeAudio(replaying: Bool = false) {
        guard isNativeMode else { return }
        nativeAudioPlayer.play(files: session.soundFiles(replaying: replaying), mediaFolder: mediaFolder)
    }

    private var answerButtons: some View {
        RatingBar(
            intervals: session.nextIntervals,
            showIntervals: showNextReviewTime,
            isDisabled: session.isAdvancing,
            shortcutsEnabled: keyboardActive,
            onRate: { rating in session.answer(rating: rating) }
        )
    }
}

/// Native input for typed-answer (`{{type:}}`) cards. Native rather than an
/// in-card HTML input because WKWebView ignores web keyboard attributes and
/// the predictive bar would offer the answer as a suggestion.
struct TypedAnswerField: View {
    @Bindable var session: ReviewSession
    @FocusState private var focused: Bool

    var body: some View {
        TextField(L("Type the answer"), text: text)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.done)
            .onSubmit { session.revealAnswer() }
            .focused($focused)
            .padding(.horizontal)
            .onAppear { focused = true }
    }

    private var text: Binding<String> {
        Binding(
            get: { session.typedAnswer },
            set: { if !session.showAnswer { session.typedAnswer = $0 } }
        )
    }
}
