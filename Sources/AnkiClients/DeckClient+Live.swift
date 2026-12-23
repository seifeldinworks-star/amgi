//
//  DeckClient+Live.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AnkiBackend
import AnkiKit
import AnkiProtoBridge
public import Dependencies
import Foundation
import Logging

private let logger = Logger(label: "com.ankiapp.deck.client")

extension DeckClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend

        return Self(
            fetchAll: {
                try await backendOffload {
                    do {
                        return try backend.invoke(.deckTree()).sortedByName
                    } catch {
                        return try backend.invoke(.deckNames).sortedByName
                    }
                }
            },
            fetchTree: {
                try await backend.invoke(.deckTree())
            },
            countsForDeck: { deckId in
                try await backend.invoke(.deckCounts(for: deckId)) ?? .zero
            },
            fetchCurrent: {
                try await backend.invoke(.getCurrentDeck)
            },
            setCurrent: { deckId in
                try await backend.invoke(.setCurrentDeck(deckId: deckId))
            },
            create: { name in
                try await backendOffload {
                    let template = try backend.invoke(.newDeck)
                    return try backend.invoke(.addDeck(template: template, name: name))
                }
            },
            rename: { deckId, name in
                try await backend.invoke(.renameDeck(deckId: deckId, newName: name))
            },
            delete: { deckId in
                try await backend.invoke(.removeDecks(deckIds: [deckId]))
            },
            rebuildFilteredDeck: { deckId in
                let count = try await backend.invoke(.rebuildFilteredDeck(deckId: deckId))
                logger.info("Rebuilt filtered deck \(deckId): \(count) cards")
                return count
            },
            emptyFilteredDeck: { deckId in
                try await backend.invoke(.emptyFilteredDeck(deckId: deckId))
                logger.info("Emptied filtered deck \(deckId)")
            },
            fillFilteredDeck: { name, cards in
                try await backendOffload {
                    let search = "cid:" + cards.map { String($0.rawValue) }.joined(separator: ",")
                    // A card is in one custom deck at a time, and the engine
                    // leaves out those of another one without a word.
                    let taken = try backend.invoke(.searchCardIds(
                        query: "\(search) deck:filtered -\(DeckSearch.term(name))"
                    ))
                    let homes = try Dictionary(grouping: taken) { try backend.invoke(.getCard(id: $0)).homeDeckID }
                    for (home, cards) in homes {
                        try backend.invoke(.setDeck(cardIds: cards, deckId: home))
                    }
                    return try saveFilteredDeck(name, FilteredSearch(
                        search: search,
                        limit: cards.count, order: .leastLikelyRemembered, reschedules: true
                    ), backend)
                }
            },
            buildFilteredDeck: { name, cards in
                try await backendOffload { try saveFilteredDeck(name, cards, backend) }
            },
            setNewLimit: { deckId, limit in
                try await backendOffload {
                    guard let deck = try backend.invoke(.deckTree()).find(deckId) else {
                        throw BackendError(kind: .notFoundError, message: "Deck \(deckId.rawValue) is gone")
                    }
                    // The engine saves one deck at a time. The deck itself comes
                    // last: until then it holds back the ones below it, so an
                    // error on the way changes nothing for its daily cards.
                    defer { backend.onCardsChanged?() }
                    for child in deck.flattened() where !child.isFiltered && child.id != deckId {
                        try writeNewLimit(limit, of: child.id, onlyRaising: true, backend)
                    }
                    try writeNewLimit(limit, of: deckId, onlyRaising: false, backend)
                }
            },
            extendLimits: { deckId, newDelta, reviewDelta in
                try await backend.invoke(.extendLimits(deckId: deckId, newDelta: newDelta, reviewDelta: reviewDelta))
                logger.info("Extended limits for deck \(deckId): new+\(newDelta) review+\(reviewDelta)")
            },
            fetchDeckConfigContext: { deckId in
                try await backend.invoke(.deckConfigsForUpdate(deckId: deckId))
            },
            getDeckConfig: { deckId in
                try await backendOffload { try currentConfig(of: deckId, backend) }
            },
            updateDeckConfigs: { request in
                try await stoppable { try backend.invoke(.updateDeckConfigs(request)) }
                logger.info("Updated deck configs for deck=\(request.targetDeckID), fsrs=\(request.fsrs)")
            },
            computeFsrsParams: { request in
                try await stoppable { try backend.invoke(.computeFsrsParams(request)) }
            },
            stopOptimizing: { try backend.invoke(.requestAbort) },
            simulateFsrsReview: { request in
                try await backend.invoke(.simulateFsrsReview(request))
            },
            simulateFsrsWorkload: { request in
                try await backend.invoke(.simulateFsrsWorkload(request))
            },
            selectDeckPreset: { deckId, config, applyToChildren in
                try await backendOffload {
                    try savePresets(
                        deckId: deckId, configs: [config], removed: [], applyToChildren: applyToChildren, backend
                    )
                }
                logger.info("Selected preset \(config.id) for deck=\(deckId)")
            },
            createDeckPreset: { deckId, baseConfig, name, applyToChildren in
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    throw BackendError(kind: .invalidInput, message: "Preset name can't be empty")
                }
                var newConfig = baseConfig
                newConfig.id = DeckConfigID(0)
                newConfig.name = trimmed
                try await backendOffload { [newConfig] in
                    try savePresets(
                        deckId: deckId, configs: [newConfig], removed: [], applyToChildren: applyToChildren, backend
                    )
                }
                logger.info("Created a preset for deck=\(deckId)")
            },
            deleteDeckPreset: { deckId, removingConfigId, fallbackConfig, applyToChildren in
                guard removingConfigId != fallbackConfig.id else {
                    throw BackendError(kind: .invalidInput, message: "Fallback preset must differ from removed preset")
                }
                try await backendOffload {
                    try savePresets(
                        deckId: deckId, configs: [fallbackConfig], removed: [removingConfigId],
                        applyToChildren: applyToChildren, backend
                    )
                }
                logger.info("Deleted preset \(removingConfigId), deck=\(deckId) fell back to \(fallbackConfig.id)")
            }
        )
    }()
}

private func saveFilteredDeck(_ name: String, _ cards: FilteredSearch, _ backend: AnkiBackend) throws -> DeckID {
    let known = try backend.invoke(.deckTree()).first { $0.isFiltered && $0.fullName == name }
    let deck = try backend.invoke(.getOrCreateFilteredDeck(deckId: known?.id ?? DeckID(0)))
    return try backend.invoke(.saveFilteredDeck(deck, name: name, cards))
}

/// Leaves the preset alone: other decks may use it too. The caller reports the
/// change, once for all decks.
private func writeNewLimit(_ limit: Int, of deckId: DeckID, onlyRaising: Bool, _ backend: AnkiBackend) throws {
    let context = try backend.invoke(.deckConfigsForUpdate(deckId: deckId))
    guard let deck = context.currentDeck,
          let preset = context.allConfig.first(where: { $0.config.id == deck.configID })?.config else { return }
    var limits = deck.limits?.inEffect ?? .init()
    let current = limits.new ?? preset.config.newPerDay
    guard onlyRaising ? current < limit : current != limit else { return }
    limits.new = limit
    var request = Request.updateDeckConfigs(context.saving([preset], limits: limits, for: deckId))
    request.changesCards = false
    try backend.invoke(request)
}

private func currentConfig(of deckId: DeckID, _ backend: AnkiBackend) throws -> DeckConfig {
    let context = try backend.invoke(.deckConfigsForUpdate(deckId: deckId))
    if let id = context.currentDeck?.configID, id.rawValue != 0 {
        return try context.allConfig.first { $0.config.id == id }?.config ?? backend.invoke(.deckConfig(for: id))
    }
    if let defaults = context.defaults { return defaults }
    throw BackendError(
        kind: .invalidInput,
        message: "Deck \(deckId.rawValue) has no valid config id and no defaults available"
    )
}

/// Saves presets for the deck and leaves its other options as they are.
private func savePresets(
    deckId: DeckID,
    configs: [DeckConfig],
    removed: [DeckConfigID],
    applyToChildren: Bool,
    _ backend: AnkiBackend
) throws {
    let context = try backend.invoke(.deckConfigsForUpdate(deckId: deckId))
    var request = context.saving(configs, limits: context.currentDeck?.limits, for: deckId)
    request.removedConfigIds = removed
    request.mode = applyToChildren ? .applyToChildren : .normal
    try backend.invoke(.updateDeckConfigs(request))
}

private extension DeckConfigsForUpdate {
    /// Saves these presets and limits and every other option as it is.
    func saving(_ configs: [DeckConfig], limits: CurrentDeck.Limits?, for deckId: DeckID) -> UpdateDeckConfigsRequest {
        UpdateDeckConfigsRequest(
            targetDeckID: deckId,
            configs: configs,
            cardStateCustomizer: cardStateCustomizer,
            limits: limits,
            newCardsIgnoreReviewLimit: newCardsIgnoreReviewLimit,
            fsrs: fsrs,
            applyAllParentLimits: applyAllParentLimits,
            fsrsHealthCheck: fsrsHealthCheck
        )
    }
}
