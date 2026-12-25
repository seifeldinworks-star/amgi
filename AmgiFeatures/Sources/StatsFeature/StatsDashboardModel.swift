//
//  StatsDashboardModel.swift
//  StatsFeature
//
//  Created by Vladimir Gusev on 27.06.2026.
//

import AppCore
import AppShared
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import UI

@Observable
@MainActor
final class StatsDashboardModel {
    var state: StatsDashboardContent.State = .loading
    private(set) var isRefreshing = false
    var decks: [DeckInfo] = [] {
        didSet { topLevelDecks = decks.filter { $0.isTopLevel } }
    }

    private(set) var topLevelDecks: [DeckInfo] = []

    private(set) var streak: StreakSummary?
    private(set) var heatmap: HeatmapCardData?
    /// The last 365 days, for how things were before the chosen period.
    private(set) var year: GraphsSnapshot?
    /// The share of cards the scheduler aims to have remembered.
    private(set) var target: Double?

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    func loadDecks() async {
        guard let decks = try? await deckClient.fetchAll() else { return }
        self.decks = decks
    }

    func loadStreak(search: String) async {
        let graphs = search.isEmpty
            ? try? await store.reviewYear()
            : try? await statsClient.fetchGraphs(search, StreakCalculator.window)
        let days = if let graphs { try? await store.streak(in: graphs.reviews.count) } else { DayStreak?.none }
        // A cancelled fetch fails too: the next one is already on its way.
        guard !Task.isCancelled else { return }
        year = graphs
        // Studying at 1 am still belongs to the day before.
        streak = if let graphs, let days {
            StreakSummary(days, reviews: graphs.reviews.count, today: AnkiDay.start(of: .now, rolloverHour: graphs.rolloverHour))
        } else {
            nil
        }
        heatmap = graphs.map {
            HeatmapCardData(
                dailyTotals: $0.reviews.count.mapValues(\.total),
                today: AnkiDay.start(of: .now, rolloverHour: $0.rolloverHour)
            )
        }
    }

    /// - Parameter deck: nil for the whole collection, which has a target only
    ///   when all of its presets share one.
    func loadTarget(deck: DeckID?) async {
        // A filtered deck has no preset, and asking for it fails.
        let asked = deck ?? topLevelDecks.first { !$0.isFiltered }?.id
        let context = if let asked { try? await deckClient.fetchDeckConfigContext(asked) } else { DeckConfigsForUpdate?.none }
        guard !Task.isCancelled else { return }
        target = context.flatMap { Self.target(in: $0, ofOneDeck: deck != nil) }
    }

    static func target(in context: DeckConfigsForUpdate, ofOneDeck: Bool) -> Double? {
        guard context.fsrs else { return nil }
        let used = context.allConfig.filter { $0.useCount > 0 }
        let targets: Set<Float> = if ofOneDeck, let deck = context.currentDeck {
            if let own = deck.limits?.desiredRetention {
                [own]
            } else {
                Set(used.filter { $0.config.id == deck.configID }.map(\.config.config.desiredRetention))
            }
        } else {
            Set(used.map(\.config.config.desiredRetention))
        }
        guard targets.count == 1, let target = targets.first, target > 0 else { return nil }
        // A Float of 0.9 is not quite 0.9.
        return (Double(target) * 1000).rounded() / 1000
    }

    func loadStats(search: String, days: Int) async {
        await AppSignpost.measure("StatsLoad") { await loadStatsBody(search: search, days: days) }
    }

    private func loadStatsBody(search: String, days: Int) async {
        if case .loaded = state { isRefreshing = true } else { state = .loading }
        defer { isRefreshing = false }
        do {
            let graphs = try await statsClient.fetchGraphs(search, days)
            guard !Task.isCancelled else { return }
            state = .loaded(graphs)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
        }
    }
}
