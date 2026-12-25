//
//  DeckListModel.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 13.06.2026.
//

import OSLog
import UI
import AppCore
import AppShared
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme

/// Data state + load/mutation logic for the Library screen. Mirrors
/// `DeckDetailModel`: the View owns navigation, sheets, and the toolbar,
/// while the model owns I/O and the engine → view-data assembly so that
/// assembly is testable in isolation and the View stays a thin
/// presentation wiring layer.
@Observable
@MainActor
final class DeckListModel {
    var state: LibraryListContent.State = .loading
    var deleteError: String?
    private(set) var exam: ExamBadgeData?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored private var tree: [DeckTreeNode] = []

    /// Two phase, deliberately. The deck rows and the hero's due counts come
    /// straight from the deck tree; the streak, sparkline, and heatmap need a
    /// 365-day revlog scan. Publishing both together meant the primary content
    /// waited on the secondary — a blank screen at launch on a large
    /// collection. Rows go out first, activity fills in.
    func load() async {
        await AppSignpost.measure("DeckListLoad") { await loadBody() }
    }

    private func loadBody() async {
        // Carry the previous activity data through a refresh rather than
        // flashing placeholders over numbers that are still on screen.
        let carried: (hero: HeroData, heatmap: HeatmapCardData?)?
        if case .loaded(_, let hero, let heatmap) = state {
            carried = (hero, heatmap)
        } else {
            carried = nil
        }

        do {
            // Separates engine wait from Swift assembly. Phase one measured
            // 145 ms in-app but only 0.44 ms against stubbed clients
            // (DeckListLoadPerformanceTests), so the cost has to be in here —
            // and it is I/O-bound, which is why the CPU profile barely sees it.
            let tree = try await AppSignpost.measure("DeckTreeFetch") {
                try await store.tree()
            }
            if tree.isEmpty {
                state = .empty
                return
            }
            self.tree = tree
            let rows = tree.map { DeckRowViewData(node: $0, colorIndex: tree.colorIndex(of: $0.id)) }
            let today = store.todayDecks
            let due = today.counts(in: tree)
            let deckCount = today.decks(in: tree).count

            state = .loaded(
                rows: rows,
                hero: HeroData(
                    totalDue: due.total,
                    deckCount: deckCount,
                    streak: carried?.hero.streak ?? 0,
                    last14Days: carried?.hero.last14Days ?? Array(repeating: 0, count: 14),
                    minutes: carried?.hero.minutes
                ),
                heatmap: carried?.heatmap
            )

            // Nested inside DeckListLoad on purpose: phase one (the deck
            // tree) and phase two (a 365-day revlog scan) have very
            // different costs, and a single interval hides which one the
            // launch path is actually waiting on.
            let (hero, heatmap) = await AppSignpost.measure("DeckListActivity") {
                await buildHeroAndHeatmap(due: due, deckCount: deckCount)
            }
            guard !Task.isCancelled else { return }
            state = .loaded(rows: rows, hero: hero, heatmap: heatmap)
            await loadExam()
        } catch is CancellationError {
            return
        } catch {
            Log.decks.error("Error loading decks: \(error)")
            // NOT .empty — that is the genuine no-decks state, and rendering a
            // failure as it told users with a full collection they had none.
            state = .failed(error.localizedDescription)
        }
    }

    func loadExam() async {
        guard let plan = ExamPlan.load(), let deck = tree.find(plan.deckID)?.asDeckInfo,
              let read = try? await ExamDeck.read(deck) else {
            if ExamPlan.load().flatMap({ tree.find($0.deckID) }) == nil { exam = nil }
            return
        }
        guard !Task.isCancelled else { return }
        exam = Self.badge(plan, read.pace(for: plan), newLimit: read.newLimit)
    }

    static func badge(_ plan: ExamPlan, _ pace: ExamPace, newLimit: Int) -> ExamBadgeData {
        guard pace.daysLeft >= 0 else { return ExamBadgeData(title: plan.name, caption: L("Exam is over"), isBehind: false) }
        let days = pace.daysLeft == 0 ? L("Today") : L("\(pace.daysLeft) days left")
        guard pace.newCards > 0, let perDay = pace.perDay else {
            return ExamBadgeData(title: plan.name, caption: days, isBehind: false)
        }
        return ExamBadgeData(
            title: plan.name, caption: L("\(days), \(perDay) new a day"), isBehind: newLimit < perDay
        )
    }

    func delete(_ id: DeckID) async {
        do {
            try await deckClient.delete(id)
        } catch {
            Log.decks.error("Delete failed: \(error)")
            deleteError = error.localizedDescription
        }
    }

    /// Returns why the deck could not be created, or nil.
    func create(_ name: String) async -> String? {
        do {
            _ = try await deckClient.create(name)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Returns why the deck could not be renamed, or nil.
    func rename(_ id: DeckID, to name: String) async -> String? {
        do {
            try await deckClient.rename(id, name)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func deck(_ id: DeckID) -> DeckInfo? { tree.find(id)?.asDeckInfo }

    /// The first of today's decks that has cards waiting.
    func firstReviewableDeck() -> DeckInfo? {
        store.todayDecks.dueDecks(in: tree).first?.asDeckInfo
    }
}

private extension DeckRowViewData {
    init(node: DeckTreeNode, colorIndex: Int) {
        self.init(
            id: node.id.rawValue,
            name: node.name,
            fullName: node.fullName,
            newCount: node.counts.newCount,
            learnCount: node.counts.learnCount,
            reviewCount: node.counts.reviewCount,
            isFiltered: node.isFiltered,
            subdeckCount: node.children.count,
            colorIndex: colorIndex
        )
    }
}

private extension DeckListModel {
    func buildHeroAndHeatmap(due: DeckCounts, deckCount: Int) async -> (HeroData, HeatmapCardData) {
        guard let graphs = try? await store.reviewYear() else {
            return (
                HeroData(
                    totalDue: due.total,
                    deckCount: deckCount,
                    streak: 0,
                    last14Days: Array(repeating: 0, count: 14)
                ),
                HeatmapCardData.empty
            )
        }
        let reviewCounts = graphs.reviews.count
        let hero = HeroData(
            totalDue: due.total,
            deckCount: deckCount,
            streak: (try? await store.streak(in: reviewCounts))?.days ?? 0,
            last14Days: StreakCalculator.lastNDaysTotals(reviews: reviewCounts, days: 14),
            minutes: await store.pace()?.minutes(for: due)
        )
        return (hero, HeatmapCardData(
            dailyTotals: reviewCounts.mapValues(\.total),
            today: AnkiDay.start(of: .now, rolloverHour: graphs.rolloverHour)
        ))
    }
}
