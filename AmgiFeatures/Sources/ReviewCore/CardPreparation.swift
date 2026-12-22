//
//  CardPreparation.swift
//  ReviewCore
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import OSLog
import SwiftUI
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

/// One card, ready to be shown.
struct PreparedCard: Sendable {
    var note: NoteRecord?
    var renderedFrontHTML = ""
    var renderedBackHTML = ""
    var cardCSS = ""
    var typedAnswerState: TypedAnswerState?
    var frontHTML = ""
    var resolvedMode = ResolvedRenderMode.html
    var resolvedByAuto = false
    var templateName: String?
    /// The back template shows the front through `{{FrontSide}}`, so the
    /// front's sounds are on the answer without being part of the answer.
    var answerRepeatsFront = true
    var deckOptions = DeckConfig.Config()
}

/// Makes the cards of one session ready to be shown: a queued card goes in, a
/// `PreparedCard` comes out. Remembers what cards share, and prepares the next
/// card while the user reads. The engine work runs off the main thread.
@MainActor
final class CardPreparation {
    @Dependency(\.notesService) private var notes
    @Dependency(\.cardRenderingService) private var rendering
    @Dependency(\.notetypesClient) private var notetypes
    @Dependency(\.decksService) private var decks

    private var knownNotetypes: [NotetypeID: Notetype] = [:]
    private var knownDeckOptions: [DeckID: DeckConfig.Config] = [:]
    private var next: (id: CardID, card: Task<PreparedCard, Never>)?

    func card(for queued: QueuedReviewCard) async -> PreparedCard {
        let prefetched = next
        next = nil
        if let prefetched {
            if prefetched.id == queued.card.id { return await prefetched.card.value }
            prefetched.card.cancel()
        }
        return remember(await prepare(queued), of: queued)
    }

    /// The same card after its note or template was edited.
    func card(for queued: QueuedReviewCard, editedFrom old: PreparedCard) async -> PreparedCard {
        dropPrefetched()
        if let notetype = old.note?.mid { knownNotetypes[notetype] = nil }
        return remember(await prepare(queued), of: queued)
    }

    /// Prepares the card that probably comes next. The queue is read again
    /// after every answer, so another card can come first; that only costs
    /// the work this would have saved.
    func prefetch(_ queued: QueuedReviewCard?) {
        dropPrefetched()
        guard let queued else { return }
        next = (queued.card.id, Task { remember(await prepare(queued), of: queued) })
    }

    func dropPrefetched() {
        next?.card.cancel()
        next = nil
    }

    /// The answer side with what the user typed compared to the right answer,
    /// or nil when the card asks for no typing.
    func answerHTML(of card: PreparedCard, typed: String) async -> String? {
        guard let state = card.typedAnswerState else { return nil }
        return await typedAnswerBackHTML(
            state: state, typedAnswer: typed, renderedBackHTML: card.renderedBackHTML, cardRendering: rendering
        )
    }

    private func prepare(_ queued: QueuedReviewCard) async -> (card: PreparedCard, notetype: Notetype?) {
        await prepareCard(
            for: queued, notes: notes, cardRendering: rendering, notetypesClient: notetypes, decks: decks,
            knownNotetypes: knownNotetypes, knownDeckOptions: knownDeckOptions[queued.card.homeDeckID]
        )
    }

    private func remember(_ prepared: (card: PreparedCard, notetype: Notetype?), of queued: QueuedReviewCard) -> PreparedCard {
        // A dropped card may have been read before an edit.
        guard !Task.isCancelled else { return prepared.card }
        if let notetype = prepared.notetype { knownNotetypes[notetype.id] = notetype }
        knownDeckOptions[queued.card.homeDeckID] = prepared.card.deckOptions
        return prepared.card
    }
}

/// Applies the R11 resolution order — template override → global preference
/// → complexity auto-detect — to one rendered card. `alwaysNative` still
/// yields `.html` when the card fails the simplicity check, so native
/// rendering is never lossy.
func resolveRenderMode(
    renderedFront: String,
    renderedBack: String,
    css: String,
    override: CardRenderEngine?,
    global: CardRenderEngine
) -> (mode: ResolvedRenderMode, byAuto: Bool) {
    let effective = override ?? global
    let simple = CardComplexity.isSimple(
        renderedFront: renderedFront,
        renderedBack: renderedBack,
        css: css
    )
    let wantNative = effective != .alwaysHTML && simple
    let mode: ResolvedRenderMode = wantNative
        ? .native(front: .parse(html: renderedFront), back: .parse(html: renderedBack))
        : .html
    return (mode, effective == .auto)
}

/// Reads the R11 engine preference + per-template override for one card.
/// UserDefaults is thread-safe, so this is callable from the off-actor
/// prepare path as well as main-actor re-resolution.
public func currentRenderEnginePreferences(mid: NotetypeID?, ord: Int) -> (global: CardRenderEngine, override: CardRenderEngine?) {
    let defaults = UserDefaults.standard
    let global = defaults.string(forKey: ReviewPreferences.Keys.cardRenderEngine)
        .flatMap(CardRenderEngine.init(rawValue:)) ?? .auto
    let overridesRaw = defaults.string(forKey: ReviewPreferences.Keys.templateRenderOverrides) ?? "{}"
    let override = mid.flatMap { TemplateRenderOverrides.engine(for: $0, ord: ord, in: overridesRaw) }
    return (global, override)
}

@concurrent
private func prepareCard(
    for queued: QueuedReviewCard,
    notes: NotesService,
    cardRendering: CardRenderingService,
    notetypesClient: NotetypesClient,
    decks: DecksService,
    knownNotetypes: [NotetypeID: Notetype],
    knownDeckOptions: DeckConfig.Config?
) async -> (card: PreparedCard, notetype: Notetype?) {
    var card = PreparedCard()
    do {
        card.note = try notes.getNote(queued.card.nid)
    } catch {
        Log.review.error("getNote failed: \(error)")
    }

    // Without its note type a card has no name for its template and asks for
    // no typing. It can still be studied.
    var notetype: Notetype?
    let ord = Int(queued.card.ord)
    if let mid = card.note?.mid {
        if let known = knownNotetypes[mid] {
            notetype = known
        } else {
            do { notetype = try await notetypesClient.get(mid) }
            catch { Log.review.error("Reading the note type failed: \(error)") }
        }
        if let notetype {
            let ownTemplate = notetype.templates.indices.contains(ord) ? notetype.templates[ord] : nil
            card.templateName = ownTemplate?.name
            // A cloze notetype has one template for every card number.
            if let template = ownTemplate ?? notetype.templates.first {
                card.answerRepeatsFront = template.config.aFormat.contains(/\{\{\s*FrontSide\s*\}\}/)
            }
        }
    }

    if let knownDeckOptions {
        card.deckOptions = knownDeckOptions
    } else {
        do {
            card.deckOptions = try decks.getDeckConfig(queued.card.homeDeckID).config
        } catch {
            // The card is still worth studying without its preset.
            Log.review.error("getDeckConfig failed: \(error)")
        }
    }

    do {
        let rendered = try cardRendering.renderCard(queued.card.id)
        card.renderedFrontHTML = rendered.frontHTML
        card.renderedBackHTML = rendered.backHTML
        card.cardCSS = rendered.cardCSS
        card.frontHTML = strippingTypedAnswerPlaceholders(from: rendered.frontHTML)
        if let note = card.note, let notetype {
            card.typedAnswerState = typedAnswerState(
                frontHTML: rendered.frontHTML, note: note, notetype: notetype,
                cardOrdinal: UInt32(max(0, queued.card.ord)), cardRendering: cardRendering
            )
        }
        let prefs = currentRenderEnginePreferences(mid: card.note?.mid, ord: ord)
        (card.resolvedMode, card.resolvedByAuto) = resolveRenderMode(
            renderedFront: rendered.frontHTML,
            renderedBack: rendered.backHTML,
            css: rendered.cardCSS,
            override: prefs.override,
            global: prefs.global
        )
        if case .html = card.resolvedMode {
            let issue = CardComplexity.complexityIssue(
                renderedFront: rendered.frontHTML,
                renderedBack: rendered.backHTML,
                css: rendered.cardCSS
            ) ?? "engine preference (global: \(prefs.global.rawValue), override: \(prefs.override?.rawValue ?? "none"))"
            Log.review.debug("card \(queued.card.id.rawValue) → HTML: \(issue)")
        }
    } catch {
        Log.review.error("Render failed for card \(queued.card.id.rawValue): \(error)")
        card.renderedFrontHTML = "<p>Error rendering card</p>"
        card.renderedBackHTML = card.renderedFrontHTML
        card.frontHTML = card.renderedFrontHTML
    }
    return (card, notetype)
}
