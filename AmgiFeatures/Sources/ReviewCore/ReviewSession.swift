//
//  ReviewSession.swift
//  ReviewCore
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import OSLog
public import SwiftUI
import AppCore
#if canImport(UIKit)
import UIKit
#endif
public import AmgiCardWeb
import AnkiClients
public import AnkiKit
import AnkiServices
import Dependencies
import Foundation

public enum ResolvedRenderMode: Equatable, Sendable {
    case native(front: NativeCardContent, back: NativeCardContent)
    case html
}

/// How many cards the session asks the engine to gather at a time.
///
/// File scope rather than a static of the class: every gather happens inside a
/// `Task.detached`, and a MainActor-isolated static is not reachable from there.
private let queueFetchLimit: Int32 = 200

@Observable @MainActor
public final class ReviewSession {
    public let deckId: DeckID

    @ObservationIgnored @Dependency(\.decksService) var decks
    @ObservationIgnored @Dependency(\.schedulerService) var scheduler
    @ObservationIgnored @Dependency(\.cardRenderingService) var cardRendering
    @ObservationIgnored @Dependency(\.collectionService) var collection
    @ObservationIgnored @Dependency(\.notesService) var notes
    @ObservationIgnored @Dependency(\.notetypesService) var notetypes
    @ObservationIgnored @Dependency(\.notetypesClient) var notetypesClient
    @ObservationIgnored @Dependency(\.cardClient) var cardClient

    public private(set) var frontHTML: String = ""
    public private(set) var backHTML: String = ""
    public private(set) var cardCSS: String = ""
    public private(set) var showAnswer: Bool = false
    public private(set) var sessionStats: SessionStats = .init()
    public private(set) var remainingCounts: DeckCounts = .zero
    public private(set) var deckName: String = ""
    public private(set) var isFinished: Bool = false
    public private(set) var canUndo: Bool = false
    public private(set) var nextIntervals: [Rating: String] = [:]
    public private(set) var replayRequestID: Int = 0       // plumbed; consumer is PR 1b
    public private(set) var stopAudioRequestID: Int = 0    // plumbed; consumer is PR 1b
    public private(set) var isAudioPlaying: Bool = false
    public private(set) var currentNote: NoteRecord?
    public private(set) var cardChromeColor: Color = .clear
    public private(set) var cardChromeIsDark: Bool = false
    public private(set) var resolvedMode: ResolvedRenderMode = .html
    public private(set) var resolvedByAuto: Bool = false
    public private(set) var templateName: String?
    public private(set) var answerRepeatsFront: Bool = true
    /// The current card's deck preset, from its home deck.
    public private(set) var deckOptions = DeckConfig.Config()
    public private(set) var answerTapCount: Int = 0
    public private(set) var tappedRating: Rating = .good
    public private(set) var undoneCount: Int = 0

    public private(set) var isAdvancing: Bool = false
    public private(set) var startError: String?
    /// The last act that failed, until the user has seen it. The card stays on
    /// screen and the counts stay where the engine last said they were.
    public var failure: Failure?
    /// What the last re-queue may tell the user, or nil when it may say nothing.
    public private(set) var studyNotice: StudyNotice?

    /// Turns cards by themselves, on the times in the deck options. Off until
    /// the user asks for it, as on the desktop.
    public private(set) var isAutoAdvancing = false {
        didSet { restartAutoAdvance() }
    }
    /// Something is in front of the card, or the app is: its time stops, and
    /// starts again once the card is back.
    public var isAutoAdvanceHeld = false {
        didSet { if isAutoAdvanceHeld != oldValue { restartAutoAdvance() } }
    }
    @ObservationIgnored private var autoAdvanceTask: Task<Void, Never>?
    /// The time ran out while a sound was playing and the deck waits for it.
    @ObservationIgnored private var autoAdvanceWaitsForAudio = false

    /// New for every card shown, also when the same card comes straight back.
    public internal(set) var reviewStartTime: ContinuousClock.Instant = .now
    private var answerShownTime: ContinuousClock.Instant?
    private var deckOptionsCache: [DeckID: DeckConfig.Config] = [:]
    var cardQueue: [QueuedReviewCard] = []
    var notetypeCache: [NotetypeID: Notetype] = [:]
    var currentQueuedCard: QueuedReviewCard?
    private var lastRating: Rating? = nil
    private var preparedNext: (id: CardID, card: PreparedCard)?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    private var studyNoticeSequence: Int = 0
    @ObservationIgnored private var studyNoticeDismissTask: Task<Void, Never>?
    /// A take-out asked for while a transition was in flight. The engine-side
    /// action has already landed, so the session's re-read waits for that
    /// transition rather than being dropped — see `finishTransition`.
    @ObservationIgnored private var pendingRequeue = false

    /// How long the take-out caption stays up: the same beat as the sync toast's
    /// success message, long enough to read and gone before it becomes chrome.
    private static let studyNoticeDisplay: Duration = .seconds(2)

    var renderedFrontHTML: String = ""
    var renderedBackHTML: String = ""
    var typedAnswerState: TypedAnswerState?
    public var typedAnswer: String = ""

    // MARK: - Computed

    public var isTypedAnswerCard: Bool {
        typedAnswerState?.expected.isEmpty == false
    }

    public var requiresTypedAnswerInput: Bool {
        isTypedAnswerCard && !showAnswer
    }

    public var currentCardOrdinal: UInt32 {
        UInt32(max(0, currentQueuedCard?.card.ord ?? 0))
    }

    public struct TemplateTarget: Identifiable, Equatable, Sendable {
        public let notetypeId: NotetypeID
        public let ordinal: Int

        public var id: String { "\(notetypeId.rawValue)-\(ordinal)" }
    }

    public var currentTemplateTarget: TemplateTarget? {
        guard let card = currentQueuedCard?.card, let note = currentNote else { return nil }
        return TemplateTarget(notetypeId: note.mid, ordinal: Int(card.ord))
    }

    public var currentCardId: CardID? {
        currentQueuedCard?.card.id
    }

    // MARK: - Session progress

    public var sessionTotal: Int {
        sessionStats.reviewed + remainingCounts.total
    }

    public var cardPosition: Int {
        min(sessionStats.reviewed + 1, max(sessionTotal, 1))
    }

    public var progressFraction: Double {
        sessionTotal > 0 ? Double(sessionStats.reviewed) / Double(sessionTotal) : 0
    }

    var currentFlag: UInt32 {
        UInt32(max(0, currentQueuedCard?.card.flags ?? 0)) & 0b111
    }

    @ObservationIgnored public private(set) lazy var mediaFolder: URL? = {
        @Dependency(\.mediaClient) var mediaClient
        return mediaClient.folderURL()
    }()

    // MARK: - Init

    public init(deckId: DeckID) {
        self.deckId = deckId
    }

    // MARK: - Public interface

    public func start() {
        guard !isAdvancing else { return }
        isAdvancing = true
        startError = nil
        // Resolve the Sendable service facades here, in the caller's
        // dependency scope, then hand them to the off-actor work.
        let decks = self.decks
        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let notetypesClient = self.notetypesClient
        let cardRendering = self.cardRendering
        let deckId = self.deckId
        Task {
            defer { finishTransition() }
            do {
                let (queue, name) = try await Task.detached { () -> (QueuedCardsResult, String) in
                    try decks.setCurrentDeck(deckId)
                    let name = (try? decks.getCurrentDeck().name) ?? ""
                    return (try scheduler.getQueuedCards(queueFetchLimit), name)
                }.value
                deckName = name
                applyFreshGather(queue)
                Log.review.info("Started with \(self.cardQueue.count) cards, counts: new=\(queue.newCount) learn=\(queue.learningCount) review=\(queue.reviewCount)")
                await advanceToNextCard(notes: notes, notetypes: notetypes, notetypesClient: notetypesClient, cardRendering: cardRendering)
            } catch {
                // NOT isFinished: that is the "queue ran dry" state and drives
                // the congratulations surface plus a success haptic. A start
                // failure gets its own state and a retry.
                Log.review.error("Start failed: \(error)")
                startError = error.localizedDescription
            }
        }
    }

    /// Flips to the answer side immediately. For typed-answer cards the diff
    /// is computed off the main actor and substituted when it lands — the
    /// `compareAnswer` FFI call used to run inline here, blocking the main
    /// thread at the exact moment of the tap.
    public func revealAnswer() {
        guard !showAnswer else { return }
        backHTML = strippingTypedAnswerPlaceholders(from: renderedBackHTML)
        showAnswer = true
        answerShownTime = .now
        restartAutoAdvance()

        guard let state = typedAnswerState else { return }
        let typed = typedAnswer
        let rendered = renderedBackHTML
        let cardRendering = self.cardRendering
        let cardId = currentCardId
        Task {
            let html = await Task.detached {
                typedAnswerBackHTML(
                    state: state,
                    typedAnswer: typed,
                    renderedBackHTML: rendered,
                    cardRendering: cardRendering
                )
            }.value
            // The card can advance while the diff is in flight; don't paste a
            // stale answer over the new card.
            guard cardId == currentCardId, showAnswer else { return }
            backHTML = html
        }
    }

    public func answer(rating: Rating) {
        guard !isAdvancing, let queued = currentQueuedCard else { return }
        isAdvancing = true

        // ContinuousClock, not Date: a backwards wall-clock adjustment
        // (NTP correction, manual change) mid-review made this negative,
        // and UInt32(negative) traps. Clamped as well, since a card left
        // open for ~49.7 days would overflow.
        let elapsed = reviewStartTime.duration(to: .now)
        let elapsedMs = elapsed.components.seconds * 1000
            + elapsed.components.attoseconds / 1_000_000_000_000_000
        let timeSpent = UInt32(min(max(elapsedMs, 0), Int64(UInt32.max)))
        let cardId = queued.card.id
        let states = queued.states
        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let notetypesClient = self.notetypesClient
        let cardRendering = self.cardRendering

        answerTapCount += 1
        tappedRating = rating

        // The interval brackets the whole tap-to-next-card wait, not the
        // synchronous prologue above: the scheduler round-trip and the
        // advance are what the user actually waits on.
        Task {
            defer { finishTransition() }
            await AppSignpost.measure("AnswerCard") {
                do {
                    let queue = try await Task.detached {
                        try scheduler.answerReviewCard(cardId, rating, timeSpent, states)
                        return try scheduler.getQueuedCards(queueFetchLimit)
                    }.value

                    sessionStats.reviewed += 1
                    if rating != .again { sessionStats.correct += 1 }
                    sessionStats.totalTimeMs += Int(timeSpent)
                    lastRating = rating
                    canUndo = true

                    applyFreshGather(queue)
                    await advanceToNextCard(notes: notes, notetypes: notetypes, notetypesClient: notetypesClient, cardRendering: cardRendering)
                } catch {
                    // Do NOT drop the card. Silently removing it from the queue
                    // and advancing meant the review was never recorded, the
                    // card was skipped for the session, remainingCounts drifted
                    // permanently from the backend's, and the user saw an
                    // entirely normal advance.
                    Log.review.error("Answer failed: \(error)")
                    failure = Failure(act: .answer, reason: error.localizedDescription)
                }
            }
        }
    }

    /// The engine's undo name for a graded card. The engine ships English only.
    private static let answerOperation = "Answer Card"

    public func undo() {
        guard canUndo, !isAdvancing else { return }
        isAdvancing = true

        let collection = self.collection
        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let notetypesClient = self.notetypesClient
        let cardRendering = self.cardRendering

        Task {
            defer { finishTransition() }
            do {
                let (operation, queue) = try await Task.detached {
                    let operation = try collection.undoLast()
                    // Re-fetch queue — Anki places the undone card at the front
                    return (operation, try scheduler.getQueuedCards(queueFetchLimit))
                }.value

                undoneCount += 1
                // undoLast() undoes the last *collection* operation, and a note
                // or template edit is reachable from this screen. Only an undone
                // answer leaves the session's stats; after an undone edit the
                // answer before it can still be undone.
                if operation == Self.answerOperation {
                    canUndo = false
                    sessionStats.reviewed = max(0, sessionStats.reviewed - 1)
                    if let last = lastRating, last != .again {
                        sessionStats.correct = max(0, sessionStats.correct - 1)
                    }
                    lastRating = nil
                }

                applyFreshGather(queue)
                await advanceToNextCard(notes: notes, notetypes: notetypes, notetypesClient: notetypesClient, cardRendering: cardRendering)
            } catch {
                Log.review.error("Undo failed: \(error)")
                failure = Failure(act: .undo, reason: error.localizedDescription)
            }
        }
    }

    public struct Failure: Equatable, Sendable {
        public enum Act: Equatable, Sendable { case answer, undo, requeue }

        public let act: Act
        /// The engine's own words.
        public let reason: String
    }

    // MARK: - Re-queue

    /// Something the session has to say without stopping the user. How it is put
    /// into words is the study screen's business. `id` rises every time, so the
    /// same notice twice is still a new cue for the caption and its haptic.
    ///
    /// Cards taken out of study are counted by identity — the ids in the queue snapshot that was thrown away,
    /// minus the ids the deck just handed back — never inferred from the totals.
    /// A card the deck still yields did not leave study, so "Forget Card" claims
    /// nothing.
    public struct StudyNotice: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case takenOutOfStudy(Int)
            case questionTimeUp
            case answerTimeUp
            case autoAdvanceOn
            case autoAdvanceOff
            /// Turned on, but the deck options give no time to advance after.
            case autoAdvanceHasNoTimes
        }

        public let id: Int
        public let kind: Kind
    }

    /// What the session does after a card is taken out of study — suspended,
    /// buried, forgotten, deleted with its note, rescheduled past today: the queue
    /// it was working through is discarded rather than repaired, the remaining
    /// counts are read again, and study continues with whatever the deck yields
    /// next. If nothing is yielded the session is finished, which is the ordinary
    /// finished surface and not an error.
    ///
    /// Re-gathering is not caution, it is the only correct option: any card change
    /// but a flag clears the engine's own study queue, so this snapshot is already
    /// stale by the time the action returns. Splicing our own array instead is the
    /// drift `answer()`'s catch block describes.
    ///
    /// Grades nothing: `sessionStats` is untouched, so a card taken out of study is
    /// never counted as reviewed.
    public func requeueAfterCardRemoval() {
        guard !isAdvancing else {
            // The card menu is not shut during a transition, so a take-out can
            // land mid-answer. The engine already has it; the session's re-read
            // waits its turn rather than being dropped, which is what would
            // leave the counts adrift until the next grade.
            // With no card on screen (start() in flight) nothing was taken out.
            if currentQueuedCard != nil { pendingRequeue = true }
            return
        }
        // Below the deferral guard: an in-flight undo still reads `lastRating`.
        // The take-out is now the last collection operation, so Undo no longer targets the answer.
        canUndo = false
        lastRating = nil
        // Deliberately not a way to start a session: with no card on screen
        // nothing was just taken out of study.
        guard currentQueuedCard != nil else { return }
        isAdvancing = true
        // The prefetch is rendering a card that has just left study. A typed-answer
        // diff already checks the card it was computed against before it lands, and
        // the advance below is what flips `showAnswer` off.
        invalidatePrefetch()

        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let notetypesClient = self.notetypesClient
        let cardRendering = self.cardRendering
        let targetNoteId = currentQueuedCard?.card.nid

        // Identity snapshot of what this action could have touched. A card-menu
        // action aims at the card on screen or at its note, so only that note's
        // queued cards are candidates: a card of another note the fresh gather
        // no longer holds left for some other reason — a sync, another device —
        // and this session does not speak for it.
        let queuedIds = Set(
            cardQueue.filter { $0.card.nid == targetNoteId }.map { $0.card.id }
        )

        Task {
            defer { finishTransition() }
            do {
                let queue = try await Task.detached {
                    try scheduler.getQueuedCards(queueFetchLimit)
                }.value

                applyFreshGather(queue)

                let gone = queuedIds.subtracting(queue.cards.map { $0.card.id }).count
                if gone > 0 {
                    show(.takenOutOfStudy(gone))
                }

                await advanceToNextCard(notes: notes, notetypes: notetypes, notetypesClient: notetypesClient, cardRendering: cardRendering)
            } catch {
                // Honest, not silent. The card stays in front of the user, the
                // counts stay where the engine last said they were, and nothing is
                // claimed about a card we never got the chance to re-gather.
                Log.review.error("Re-queue failed: \(error)")
                failure = Failure(act: .requeue, reason: error.localizedDescription)
            }
        }
    }

    public func updateAudioPlaying(_ playing: Bool) {
        isAudioPlaying = playing
        if !playing, autoAdvanceWaitsForAudio { autoAdvance() }
    }

    public func toggleAutoAdvance() {
        isAutoAdvancing.toggle()
        if !isAutoAdvancing {
            show(.autoAdvanceOff)
        } else if deckOptions.secondsToShowQuestion > 0 || deckOptions.secondsToShowAnswer > 0 {
            show(.autoAdvanceOn)
        } else {
            show(.autoAdvanceHasNoTimes)
        }
    }

    /// What the answer timer shows: up to the deck's longest recorded time, and
    /// standing still on the answer if the deck says so.
    public var timeOnCard: Duration {
        let end = deckOptions.stopTimerOnAnswer ? answerShownTime ?? .now : .now
        return min(reviewStartTime.duration(to: end), longestTimeOnCard)
    }

    public var isTimerRunning: Bool {
        timeOnCard < longestTimeOnCard && !(deckOptions.stopTimerOnAnswer && showAnswer)
    }

    private var longestTimeOnCard: Duration {
        .seconds(deckOptions.capAnswerTimeToSecs)
    }

    /// The sounds of the side on screen, for renderers without a page of their
    /// own to play them. `replaying` is the user asking for them again.
    public func soundFiles(replaying: Bool) -> [String] {
        guard replaying || !deckOptions.disableAutoplay else { return [] }
        let front = CardText.soundFilenames(in: renderedFrontHTML)
        guard showAnswer else { return front }
        var answer = CardText.soundFilenames(in: renderedBackHTML)
        if answerRepeatsFront, let repeated = answer.firstRange(of: front) {
            answer.removeSubrange(repeated)
        }
        return replaying && !deckOptions.skipQuestionWhenReplayingAnswer ? front + answer : answer
    }

    public func updateCardChrome(color: Color, isDark: Bool) {
        cardChromeColor = color
        cardChromeIsDark = isDark
    }

    public func bumpReplayRequest() {
        replayRequestID += 1
    }

    public func bumpStopAudioRequest() {
        stopAudioRequestID += 1
    }

    /// Re-renders the current card after the note or template was edited.
    /// The whole engine round-trip runs off the main actor — it used to call
    /// `getNote` and `renderCard` inline, blocking the main thread while the
    /// edit sheet was dismissing.
    public func refreshAfterEdit() async {
        guard let queued = currentQueuedCard else { return }
        invalidatePrefetch()   // the edit may have changed a shared notetype

        let notes = self.notes
        let notetypes = self.notetypes
        let notetypesClient = self.notetypesClient
        let cardRendering = self.cardRendering
        // The edit may have been to the template itself.
        let cache = notetypeCache.filter { $0.key != currentNote?.mid }
        let decks = self.decks
        let deckOptionsCache = self.deckOptionsCache
        let prepared = await Task.detached {
            await prepareCard(
                for: queued,
                notes: notes,
                notetypes: notetypes,
                cardRendering: cardRendering,
                notetypesClient: notetypesClient,
                notetypeCache: cache,
                decks: decks,
                deckOptionsCache: deckOptionsCache
            )
        }.value

        guard currentQueuedCard?.card.id == queued.card.id else { return }

        currentNote = prepared.note
        if let notetype = prepared.notetype {
            notetypeCache[notetype.id] = notetype
        }
        renderedFrontHTML = prepared.renderedFrontHTML
        renderedBackHTML = prepared.renderedBackHTML
        cardCSS = prepared.cardCSS
        typedAnswerState = prepared.typedAnswerState
        templateName = prepared.templateName
        answerRepeatsFront = prepared.answerRepeatsFront
        frontHTML = prepared.frontHTML
        backHTML = strippingTypedAnswerPlaceholders(from: prepared.renderedBackHTML)
        reresolveCurrentCard()

        if showAnswer, let state = prepared.typedAnswerState {
            // Re-substitute the back placeholder with the diff; the typed text
            // survives the sheet round-trip in `typedAnswer`.
            let typed = typedAnswer
            let rendered = prepared.renderedBackHTML
            let html = await Task.detached {
                typedAnswerBackHTML(
                    state: state,
                    typedAnswer: typed,
                    renderedBackHTML: rendered,
                    cardRendering: cardRendering
                )
            }.value
            guard currentQueuedCard?.card.id == queued.card.id, showAnswer else { return }
            backHTML = html
        }
    }

    /// Re-runs render-mode resolution for the current card against the
    /// latest engine preference / overrides (RenderModeSheet writes).
    /// Cheap: reuses the already-rendered HTML.
    public func reresolveCurrentCard() {
        // The prefetched card was prepared against the *old* preferences.
        invalidatePrefetch()
        guard let queued = currentQueuedCard else { return }
        let prefs = currentRenderEnginePreferences(mid: currentNote?.mid, ord: Int(queued.card.ord))
        let resolution = resolveRenderMode(
            renderedFront: renderedFrontHTML,
            renderedBack: renderedBackHTML,
            css: cardCSS,
            override: prefs.override,
            global: prefs.global
        )
        resolvedMode = resolution.mode
        resolvedByAuto = resolution.byAuto
    }
}

private extension ReviewSession {
    // MARK: - Private: transitions

    /// Clears the transition gate, then honours a take-out that asked while it
    /// was shut. Nothing may set `isAdvancing = false` on its own: a dropped
    /// re-queue is a session whose counts no longer match the deck's.
    func finishTransition() {
        isAdvancing = false
        if pendingRequeue {
            pendingRequeue = false
            requeueAfterCardRemoval()
        }
    }

    /// Assign a freshly gathered queue and the counts that came with it. Every
    /// path that changes a card goes through here; nothing edits `cardQueue` in
    /// place, because the engine has already thrown its own queue away.
    func applyFreshGather(_ queue: QueuedCardsResult) {
        cardQueue = queue.cards
        remainingCounts = DeckCounts(
            newCount: queue.newCount,
            learnCount: queue.learningCount,
            reviewCount: queue.reviewCount
        )
    }

    // MARK: - Private: card advancement

    /// Advances to the next queued card. Pops the queue on the main actor,
    /// then renders the card off the main actor via `Task.detached` and
    /// assigns the resulting state back here. The scheduler/queue mutation
    /// already happened in the caller; this only prepares display state.
    func advanceToNextCard(
        notes: NotesService,
        notetypes: NotetypesService,
        notetypesClient: NotetypesClient,
        cardRendering: CardRenderingService
    ) async {
        guard let next = cardQueue.first else {
            isFinished = true
            currentQueuedCard = nil
            currentNote = nil
            invalidatePrefetch()
            restartAutoAdvance()
            return
        }
        // An undo brings a card back to a session that had run out.
        isFinished = false

        let prepared: PreparedCard
        if let hit = preparedNext, hit.id == next.card.id {
            prepared = hit.card
        } else {
            let cache = notetypeCache
            let decks = self.decks
            let deckOptionsCache = self.deckOptionsCache
            prepared = await Task.detached {
                await prepareCard(
                    for: next,
                    notes: notes,
                    notetypes: notetypes,
                    cardRendering: cardRendering,
                    notetypesClient: notetypesClient,
                    notetypeCache: cache,
                    decks: decks,
                    deckOptionsCache: deckOptionsCache
                )
            }.value
        }
        preparedNext = nil

        currentQueuedCard = next
        currentNote = prepared.note
        if let notetype = prepared.notetype {
            notetypeCache[notetype.id] = notetype
        }
        resolvedMode = prepared.resolvedMode
        resolvedByAuto = prepared.resolvedByAuto
        templateName = prepared.templateName
        answerRepeatsFront = prepared.answerRepeatsFront
        deckOptions = prepared.deckOptions
        deckOptionsCache[next.card.homeDeckID] = prepared.deckOptions
        renderedFrontHTML = prepared.renderedFrontHTML
        renderedBackHTML = prepared.renderedBackHTML
        cardCSS = prepared.cardCSS
        typedAnswerState = prepared.typedAnswerState
        typedAnswer = ""
        frontHTML = prepared.frontHTML
        backHTML = prepared.renderedBackHTML  // back substitution happens at reveal
        nextIntervals = next.nextIntervals
        showAnswer = false
        reviewStartTime = .now
        answerShownTime = nil
        stopAudioRequestID += 1
        restartAutoAdvance()

        // Spend the user's reading time rendering the card after this one.
        prefetchFollowingCard(
            notes: notes,
            notetypes: notetypes,
            notetypesClient: notetypesClient,
            cardRendering: cardRendering
        )
    }

    // MARK: - Prefetch

    /// Renders the card after the current one while the user reads, into a
    /// single-slot cache. Speculative: the queue is re-fetched on every
    /// answer, so a learning card can resurface and change the head — a miss
    /// just costs the work we would have done anyway.
    func prefetchFollowingCard(
        notes: NotesService,
        notetypes: NotetypesService,
        notetypesClient: NotetypesClient,
        cardRendering: CardRenderingService
    ) {
        prefetchTask?.cancel()
        guard cardQueue.count > 1 else {
            preparedNext = nil
            return
        }
        let next = cardQueue[1]
        guard preparedNext?.id != next.card.id else { return }
        preparedNext = nil

        let cache = notetypeCache
        let decks = self.decks
        let deckOptionsCache = self.deckOptionsCache
        prefetchTask = Task { [weak self] in
            let prepared = await Task.detached {
                await prepareCard(
                    for: next,
                    notes: notes,
                    notetypes: notetypes,
                    cardRendering: cardRendering,
                    notetypesClient: notetypesClient,
                    notetypeCache: cache,
                    decks: decks,
                    deckOptionsCache: deckOptionsCache
                )
            }.value
            guard !Task.isCancelled else { return }
            self?.preparedNext = (id: next.card.id, card: prepared)
        }
    }

    func invalidatePrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        preparedNext = nil
    }

    // MARK: - Auto advance

    /// Every change of side, card or setting starts the current side's time
    /// from zero.
    func restartAutoAdvance() {
        autoAdvanceTask?.cancel()
        autoAdvanceWaitsForAudio = false
        guard isAutoAdvancing, !isAutoAdvanceHeld, currentQueuedCard != nil else { return }
        let seconds = showAnswer ? deckOptions.secondsToShowAnswer : deckOptions.secondsToShowQuestion
        guard seconds > 0 else { return }
        autoAdvanceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Double(seconds)))
            guard !Task.isCancelled else { return }
            self?.autoAdvance()
        }
    }

    func autoAdvance() {
        if deckOptions.waitForAudio, isAudioPlaying {
            autoAdvanceWaitsForAudio = true
            return
        }
        autoAdvanceWaitsForAudio = false
        guard showAnswer else {
            switch deckOptions.questionAction {
            case .showAnswer: revealAnswer()
            case .showReminder: show(.questionTimeUp)
            }
            return
        }
        switch deckOptions.answerAction {
        case .buryCard: buryCurrentCard()
        case .answerAgain: answer(rating: .again)
        case .answerHard: answer(rating: .hard)
        case .answerGood: answer(rating: .good)
        case .showReminder: show(.answerTimeUp)
        }
    }

    func buryCurrentCard() {
        guard !isAdvancing, let cardId = currentCardId else { return }
        let cardClient = self.cardClient
        Task {
            do {
                try await cardClient.bury([cardId])
                requeueAfterCardRemoval()
            } catch {
                Log.review.error("Bury failed: \(error)")
                failure = Failure(act: .requeue, reason: error.localizedDescription)
            }
        }
    }

    /// The caption is acknowledgment, not a control: it says what happened and
    /// leaves. Cancelling first is what keeps a second notice from being cut
    /// short by the first one's dismiss timer.
    func show(_ kind: StudyNotice.Kind) {
        studyNoticeSequence += 1
        studyNotice = StudyNotice(id: studyNoticeSequence, kind: kind)
        studyNoticeDismissTask?.cancel()
        studyNoticeDismissTask = Task { [weak self] in
            try? await Task.sleep(for: Self.studyNoticeDisplay)
            guard !Task.isCancelled else { return }
            self?.studyNotice = nil
        }
    }

}

#if DEBUG
extension ReviewSession {
    /// Builds a session with canned display state for SwiftUI previews.
    /// Never calls `start()`, so it touches no backend — `ReviewContent`
    /// previews render the card or finished surface deterministically.
    /// Lives in this file so it can set the `private(set)` display state.
    /// Public because `ReviewContent`'s previews live in the app target.
    public static func preview(
        showAnswer: Bool = false,
        isFinished: Bool = false,
        front: String = "<div class=\"card\">猫</div>",
        back: String = "<div class=\"card\">猫<hr>cat — a small domesticated feline</div>",
        reviewed: Int = 7,
        counts: DeckCounts = DeckCounts(newCount: 5, learnCount: 2, reviewCount: 13)
    ) -> ReviewSession {
        let session = ReviewSession(deckId: DeckID(1))
        session.frontHTML = front
        session.backHTML = back
        session.cardCSS = """
        .card { font-family: -apple-system; font-size: 30px; text-align: center; padding: 24px; }
        hr { margin: 20px 0; border: none; border-top: 1px solid #ccc; }
        """
        session.showAnswer = showAnswer
        session.isFinished = isFinished
        session.sessionStats = SessionStats(reviewed: reviewed, correct: 6, totalTimeMs: 42_000)
        session.remainingCounts = counts
        session.deckName = "한국어 · Vocab Typing"
        session.nextIntervals = [.again: "<1m", .hard: "8m", .good: "1d", .easy: "4d"]
        session.canUndo = reviewed > 0
        session.templateName = "Card 1"
        return session
    }
}
#endif
