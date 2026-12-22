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
        // A cancelled fetch fails too: the next one is already on its way.
        guard !Task.isCancelled else { return }
        streak = graphs.map { StreakSummary(reviews: $0.reviews.count) }
        heatmap = graphs.map { HeatmapCardData(dailyTotals: $0.reviews.count.mapValues(\.total)) }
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
