//
//  DeckDetailModel.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import OSLog
import AppCore
import Foundation
import Theme
import AppShared
import UI
import AnkiKit
import AnkiClients
import Dependencies

/// Data state for the deck-detail screen. Action methods return their
/// outcome (error message / `Result`) instead of mutating presentation
/// flags — the Container translates those outcomes into `Destination`
/// transitions, keeping a single source of truth for what's on screen.
@Observable
@MainActor
final class DeckDetailModel {
    let deck: DeckInfo

    /// Flips true once the first `loadCounts()` resolves, so the screen
    /// can show `.loading` until then instead of inferring it from
    /// zero-valued data (which can't tell "empty deck" from "not loaded").
    private(set) var hasLoaded = false

    private(set) var loadError: String?
    var counts: DeckCounts = .zero
    var childDecks: [DeckTreeNode] = []
    private(set) var colorIndex = 0
    var statsSnapshot: DeckDetailStats.Snapshot?

    private(set) var cardTotal: Int?
    private var pace: StudyPace?
    /// How long the due cards should take, as fast as the user studies.
    var minutes: Int? { pace?.minutes(for: counts) }
    /// The deck as it was read, and how long it takes to finish.
    private var toFinish: (deck: ExamDeck, forecast: DeckFinish)?
    /// Nil until the user chose.
    private var daysAWeek: Int?
    /// How long it takes to finish the deck. Nil when it has no new cards.
    var finish: DeckFinishCardData? {
        toFinish.map { Self.finish($0.deck, $0.forecast, daysAWeek: daysAWeek, waiting: counts) }
    }

    var isEmpty: Bool { Self.isEmpty(cardTotal: cardTotal, counts: counts, childDecks: childDecks) }

    static func isEmpty(cardTotal: Int?, counts: DeckCounts, childDecks: [DeckTreeNode]) -> Bool {
        if let cardTotal { return cardTotal == 0 }
        return counts.total == 0 && childDecks.isEmpty
    }

    var actionInFlight = false
    var feedback: String?
    var exportInProgress = false

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored private var statsTask: Task<Void, Never>?
    @ObservationIgnored private var feedbackTask: Task<Void, Never>?

    enum ExportOutcome {
        case success(URL)
        case failure(String)
    }

    init(deck: DeckInfo) {
        self.deck = deck
        daysAWeek = StudyDaysAWeek.load(deck.id)
    }

    func study(daysAWeek: Int) {
        self.daysAWeek = daysAWeek
        StudyDaysAWeek.save(daysAWeek, for: deck.id)
    }

    func loadCounts() async {
        do {
            counts = try await deckClient.countsForDeck(deck.id)
            loadError = nil
        } catch is CancellationError {
            return
        } catch {
            Log.decks.error("Error loading counts for deck \(self.deck.id.rawValue): \(error)")
            loadError = error.localizedDescription
        }
        hasLoaded = true
    }

    func loadChildren() async {
        do {
            let tree = try await store.tree()
            childDecks = tree.find(deck.id)?.children ?? []
            colorIndex = tree.colorIndex(of: deck.id)
        } catch is CancellationError {
            return
        } catch {
            childDecks = []
        }
    }

    /// Fires the per-deck stats fetch off the main actor, cancels any
    /// in-flight call, and writes the projected snapshot back when done.
    /// The screen never blocks waiting for stats — counts render first.
    func loadStats() {
        statsTask?.cancel()
        let deckName = deck.name
        statsTask = Task { [weak self, statsClient, store] in
            // The whole collection says more about the pace than one deck.
            if let pace = await store.pace(), !Task.isCancelled { self?.pace = pace }
            let toFinish = await self?.readFinish()
            if !Task.isCancelled { self?.toFinish = toFinish }
            // search syntax matches the Anki desktop "deck:" filter.
            let search = DeckSearch.term(deckName)
            let graphs = try? await statsClient.fetchGraphs(search, StreakCalculator.window)
            let streak = if let graphs { (try? await store.streak(in: graphs.reviews.count))?.days ?? 0 } else { 0 }
            guard !Task.isCancelled, let self else { return }
            if let graphs {
                self.cardTotal = graphs.cardCounts.includingInactive.total
                self.statsSnapshot = DeckDetailStats.project(graphs: graphs, streak: streak, isEmpty: self.isEmpty)
            } else {
                self.statsSnapshot = DeckDetailStats.Snapshot(
                    insights: .empty,
                    subtitle: self.isEmpty ? L("No cards yet · Add some to start studying") : ""
                )
            }
        }
    }

    private func readFinish() async -> (ExamDeck, DeckFinish)? {
        guard !deck.isFiltered, var read = try? await ExamDeck.read(deck), read.newCards > 0,
              let forecast = try? await statsClient.finishDeck(deck.id, read.newCards, read.startedToday, read.newLimit)
        else { return nil }
        read.suspended = (try? await cardClient.search("\(DeckSearch.term(deck.name)) is:new is:suspended").count) ?? 0
        return (read, forecast)
    }

    /// Without a choice it is for as many days a week as the user studied lately.
    static func finish(
        _ deck: ExamDeck, _ forecast: DeckFinish, daysAWeek: Int?, waiting: DeckCounts, today: Date = .now,
        calendar: Calendar = .current
    ) -> DeckFinishCardData {
        let daysAWeek = daysAWeek ?? forecast.usualDays ?? 7
        let plan = forecast.plans[daysAWeek - 1], minutes = plan.seconds / 60, hasPlan = deck.newLimit > 0
        // Seven days a week leave out no day.
        let studyDays = forecast.plans[6].days
        let start = AnkiDay.start(of: today, rolloverHour: deck.rolloverHour, calendar: calendar)
        return DeckFinishCardData(
            newCards: deck.newCards, suspended: deck.suspended, minutes: whole(minutes),
            likely: whole(minutes * forecast.likely.lowerBound)...whole(minutes * forecast.likely.upperBound),
            isSettled: forecast.isSettled, daysAWeek: daysAWeek,
            day: hasPlan ? calendar.date(byAdding: .day, value: plan.days - 1, to: start) : nil,
            minutesPerDay: hasPlan ? whole(minutes / Double(studyDays)) : nil,
            isHeldUp: waiting.newCount == 0 && waiting.reviewCount > 0 && deck.newLimit > deck.startedToday
        )
    }

    private static func whole(_ minutes: Double) -> Int { max(1, Int(minutes.rounded())) }

    func showFeedback(_ text: String) {
        feedbackTask?.cancel()
        feedback = text
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.feedback = nil
        }
    }

    /// Returns nil on success; otherwise an error message to surface.
    func rebuild() async -> String? {
        actionInFlight = true
        defer { actionInFlight = false }
        do {
            let count = try await deckClient.rebuildFilteredDeck(deck.id)
            showFeedback(L("Rebuilt with \(count) cards"))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Returns nil on success; otherwise an error message to surface.
    func empty() async -> String? {
        actionInFlight = true
        defer { actionInFlight = false }
        do {
            try await deckClient.emptyFilteredDeck(deck.id)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Raises today's new *or* review limit for this deck. Returns nil on
    /// success; otherwise an error message to surface.
    func extendLimit(_ kind: DeckLimitKind, by delta: Int32) async -> String? {
        actionInFlight = true
        defer { actionInFlight = false }
        do {
            try await deckClient.extendLimits(
                deck.id,
                kind == .new ? delta : 0,
                kind == .review ? delta : 0
            )
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func exportDeck() async -> ExportOutcome {
        exportInProgress = true
        defer { exportInProgress = false }
        do {
            return .success(try await ImportHelper.exportDeck(deckId: deck.id, deckName: deck.name))
        } catch {
            return .failure(L("Failed to export deck: \(error.localizedDescription)"))
        }
    }

    /// Returns nil on success; otherwise an error message to surface.
    func createSubdeck(_ name: String) async -> String? {
        // A "::" in the name would make several decks, one inside the other.
        let ownName = name.replacingOccurrences(of: DeckName.separator, with: "_")
        let fullName = deck.name + DeckName.separator + ownName
        do {
            _ = try await deckClient.create(fullName)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
