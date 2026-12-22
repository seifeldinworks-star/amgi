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
import Dependencies
import Foundation
import Sharing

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
    var topic = CardTopic()
}

/// What the tags and the deck of a card say it is about.
public struct CardTopic: Equatable, Sendable {
    /// The one that says most about it first.
    public var systems: [MedicalSystem] = []
    /// The question banks it was made from.
    public var sources: [QuestionBank.Source] = []

    public var isEmpty: Bool { systems.isEmpty && sources.isEmpty }
}

/// Makes the cards of one session ready to be shown: a queued card goes in, a
/// `PreparedCard` comes out. Remembers what cards share, and prepares the next
/// card while the user reads. The engine work runs off the main thread.
@MainActor
final class CardPreparation {
    @Dependency(\.noteClient) private var notes
    @Dependency(\.cardRenderingClient) private var rendering
    @Dependency(\.notetypesClient) private var notetypes
    @Dependency(\.deckClient) private var decks

    private var knownNotetypes: [NotetypeID: Notetype] = [:]
    private var knownDeckOptions: [DeckID: DeckConfig.Config] = [:]
    private var deckNames: Task<[DeckID: String], Never>?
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

    private func prepare(_ queued: QueuedReviewCard) async -> ReadCard {
        var read = await prepareCard(
            for: queued, notes: notes, cardRendering: rendering, notetypesClient: notetypes, decks: decks,
            knownNotetypes: knownNotetypes, knownDeckOptions: knownDeckOptions[queued.card.homeDeckID]
        )
        read.card.topic = await cardTopic(
            tags: read.card.note?.tags ?? "", deckName: allDeckNames().value[queued.card.homeDeckID]
        )
        return read
    }

    private func allDeckNames() -> Task<[DeckID: String], Never> {
        if let deckNames { return deckNames }
        let task = Task { [decks] in
            let all = (try? await decks.fetchAll()) ?? []
            return Dictionary(all.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        }
        deckNames = task
        return task
    }

    private func remember(_ prepared: ReadCard, of queued: QueuedReviewCard) -> PreparedCard {
        // A dropped card may have been read before an edit.
        guard !Task.isCancelled else { return prepared.card }
        if let notetype = prepared.notetype { knownNotetypes[notetype.id] = notetype }
        if let options = prepared.deckOptions { knownDeckOptions[queued.card.homeDeckID] = options }
        return prepared.card
    }
}

@concurrent
private func cardTopic(tags: String, deckName: String?) async -> CardTopic {
    let tags = tags.split(separator: " ").map(String.init)
    var sorter = MedicalSorter()
    return CardTopic(
        systems: sorter.sort(tags: tags, deckName: deckName).systems, sources: QuestionBank.sources(in: tags)
    )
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

/// The render engine chosen in the settings, and the one chosen for this
/// card's template.
public func currentRenderEnginePreferences(mid: NotetypeID?, ord: Int) -> (global: CardRenderEngine, override: CardRenderEngine?) {
    @SharedReader(.cardRenderEngine) var global
    @SharedReader(.templateRenderOverrides) var overrides
    let override = mid.flatMap { TemplateRenderOverrides.engine(for: $0, ord: ord, in: overrides) }
    return (global, override)
}

/// A prepared card, with what was read for it. A part is nil when reading it failed.
private typealias ReadCard = (card: PreparedCard, notetype: Notetype?, deckOptions: DeckConfig.Config?)

@concurrent
private func prepareCard(
    for queued: QueuedReviewCard,
    notes: NoteClient,
    cardRendering: CardRenderingClient,
    notetypesClient: NotetypesClient,
    decks: DeckClient,
    knownNotetypes: [NotetypeID: Notetype],
    knownDeckOptions: DeckConfig.Config?
) async -> ReadCard {
    var card = PreparedCard()
    do {
        card.note = try await notes.fetch(queued.card.nid)
    } catch {
        Log.review.error("Reading the note failed: \(error)")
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

    var deckOptions = knownDeckOptions
    if deckOptions == nil {
        do {
            deckOptions = try await decks.getDeckConfig(queued.card.homeDeckID).config
        } catch {
            // The card is still worth studying without its preset.
            Log.review.error("getDeckConfig failed: \(error)")
        }
    }
    if let deckOptions { card.deckOptions = deckOptions }

    do {
        let rendered = try await cardRendering.renderCard(queued.card.id)
        card.renderedFrontHTML = rendered.frontHTML
        card.renderedBackHTML = rendered.backHTML
        card.cardCSS = rendered.cardCSS
        card.frontHTML = strippingTypedAnswerPlaceholders(from: rendered.frontHTML)
        if let note = card.note, let notetype {
            card.typedAnswerState = await typedAnswerState(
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
    return (card, notetype, deckOptions)
}
