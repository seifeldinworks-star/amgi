//
//  StatsDashboardView.swift
//  StatsFeature
//
//  Created by Vladimir Gusev on 10.08.2026.
//

package import SwiftUI
import Theme
import UI
import StatsCharts
import AnkiKit
import AnkiClients
import AppShared
import Dependencies

package struct StatsDashboardView: View {
    @Environment(\.palette) private var palette

    @Dependency(\.collectionStore) private var store

    @State private var model = StatsDashboardModel()
    @State private var period: StatsPeriod = .month
    @State private var selectedDeck: DeckInfo?
    @State private var showsMedical = false
    /// The Study tab plans the day with it too, and sorting the cards is slow.
    private let medical: MedicalStatsModel

    package init(medical: MedicalStatsModel) {
        self.medical = medical
    }

    package var body: some View {
        StatsDashboardContent(
            state: state,
            period: period,
            selectedDeck: selectedDeck,
            topLevelDecks: model.topLevelDecks,
            onSelectDeck: { selectedDeck = $0 },
            onSelectPeriod: { period = $0 },
            onRetry: { Task { await reloadStats() } },
            improve: medical.report,
            onOpenMedical: { showsMedical = true },
            streak: model.streak,
            heatmap: model.heatmap,
            year: model.year,
            target: model.target,
            isRefreshing: model.isRefreshing
        )
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .navigationTitle(L("Statistics"))
        .navigationDestination(isPresented: $showsMedical) { MedicalStatsView(model: medical) }
        .task(id: streakQuery) {
            await model.loadDecks()
            await model.loadTarget(deck: selectedDeck?.id)
        }
        .task(id: medical.query(at: store.generation)) {
            await medical.load(medical.query(at: store.generation))
        }
        .task(id: FadingQuery(version: medical.version, deckName: selectedDeck?.name)) {
            await medical.loadFading(in: selectedDeck?.name)
        }
        .task(id: query) { await reloadStats() }
        .task(id: streakQuery) { await model.loadStreak(search: search) }
        .refreshable {
            await reloadStats()
            await model.loadStreak(search: search)
        }
    }
}

private struct StatsQuery: Equatable {
    let generation: Int
    let periodDays: Int
    let deckName: String?
}

private struct FadingQuery: Equatable {
    let version: Int
    let deckName: String?
}

private struct StreakQuery: Equatable {
    let generation: Int
    let deckName: String?
}

private extension StatsDashboardView {
    var query: StatsQuery {
        StatsQuery(
            generation: store.generation,
            periodDays: period.days,
            deckName: selectedDeck?.name
        )
    }

    var streakQuery: StreakQuery {
        StreakQuery(generation: store.generation, deckName: selectedDeck?.name)
    }

    /// With what is known now from the engine that knows it best.
    var state: StatsDashboardContent.State {
        guard case .loaded(var graphs) = model.state else { return model.state }
        if let known = medical.known(in: selectedDeck?.name) { graphs.retrievability = known }
        graphs.fading = medical.fading
        return .loaded(graphs)
    }

    var search: String {
        selectedDeck.map { DeckSearch.term($0.name) } ?? ""
    }

    func reloadStats() async {
        await model.loadStats(search: search, days: period.days)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.statsClient = .previewValue
        $0.deckClient = .previewValue
    }
    NavigationStack {
        StatsDashboardView(medical: MedicalStatsModel())
    }
}
#endif
