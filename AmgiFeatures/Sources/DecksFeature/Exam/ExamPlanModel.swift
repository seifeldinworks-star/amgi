//
//  ExamPlanModel.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import Observation
import Theme

/// The new cards of a deck, and how fast they come up now.
struct ExamDeck: Equatable, Sendable {
    var newCards = 0
    var startedToday = 0
    var rolloverHour = 4
    /// New, but suspended, so they never come up.
    var suspended = 0
    var cards = 0
    var newLimit = 0
    var reviewLimit = 0
    var newCardsIgnoreReviewLimit = false
}

extension ExamDeck {
    @MainActor
    static func read(_ deck: DeckInfo) async throws -> ExamDeck {
        @Dependency(\.cardClient) var cardClient
        @Dependency(\.deckClient) var deckClient
        @Dependency(\.collectionStore) var store
        let term = DeckSearch.term(deck.name)
        var read = ExamDeck()
        read.newCards = try await cardClient.search("\(term) is:new -is:suspended").count
        read.startedToday = try await cardClient.search("\(term) introduced:1 -is:new").count
        if let year = try? await store.reviewYear() { read.rolloverHour = year.rolloverHour }
        let context = try await deckClient.fetchDeckConfigContext(deck.id)
        read.newCardsIgnoreReviewLimit = context.newCardsIgnoreReviewLimit
        if let current = context.currentDeck {
            let preset = context.allConfig.first { $0.config.id == current.configID }?.config.config
            read.newLimit = current.limits?.new ?? preset?.newPerDay ?? 0
            read.reviewLimit = current.limits?.review ?? preset?.reviewsPerDay ?? 0
        }
        return read
    }

    func pace(for plan: ExamPlan) -> ExamPace {
        ExamPace(plan, newCards: newCards, startedToday: startedToday, rolloverHour: rolloverHour)
    }
}

@Observable
@MainActor
final class ExamPlanModel {
    var name = ""
    var date = Calendar.current.date(byAdding: .day, value: 90, to: .now) ?? .now
    var deckID: DeckID?
    var reviewDays = 7

    private(set) var decks: [DeckInfo] = []
    private(set) var deck: ExamDeck?
    private(set) var hasPlan = false
    private(set) var isSaving = false
    /// The minutes a day that this many new cards take, from the user's pace.
    private(set) var pace: StudyPace?
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    var plan: ExamPlan? {
        deckID.map {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return ExamPlan(name: name.isEmpty ? L("Exam") : name, date: date, deckID: $0, reviewDays: reviewDays)
        }
    }

    var examPace: ExamPace? {
        guard let plan, let deck else { return nil }
        return deck.pace(for: plan)
    }

    func load() async {
        do {
            let tree = try await store.tree()
            decks = tree.flattened().filter { !$0.isFiltered }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        if let saved = ExamPlan.load(), decks.contains(where: { $0.id == saved.deckID }) {
            (name, date, deckID, reviewDays) = (saved.name, saved.date, saved.deckID, saved.reviewDays)
            hasPlan = true
        } else if deckID == nil {
            // The deck on top of the list that has the most waiting is the
            // likeliest one, and it can be changed.
            deckID = decks.filter(\.isTopLevel).max { $0.counts.newCount < $1.counts.newCount }?.id
        }
        pace = (try? await store.reviewYear()).flatMap { StudyPace($0.reviews) }
    }

    func loadDeck() async {
        guard let chosen = decks.first(where: { $0.id == deckID }) else { return }
        deck = nil
        do {
            let term = DeckSearch.term(chosen.name)
            var read = try await ExamDeck.read(chosen)
            read.suspended = try await cardClient.search("\(term) is:new is:suspended").count
            read.cards = try await cardClient.search("\(term) -is:suspended").count
            guard !Task.isCancelled else { return }
            deck = read
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Minutes a day for the new cards alone.
    func minutes(perDay: Int) -> Int? { pace?.minutes(for: DeckCounts(newCount: perDay, learnCount: 0, reviewCount: 0)) }

    /// Whether today's reviews and this many new cards go over the review limit.
    func reviewLimitHoldsBack(perDay: Int) -> Bool {
        guard let deck, !deck.newCardsIgnoreReviewLimit else { return false }
        let due = decks.first { $0.id == deckID }?.counts.reviewCount ?? 0
        return due + perDay > deck.reviewLimit
    }

    func save() {
        ExamPlan.save(plan)
        hasPlan = true
    }

    func remove() {
        ExamPlan.save(nil)
        hasPlan = false
    }

    /// Saves the plan and makes the deck show this many new cards a day.
    func follow(_ perDay: Int) async -> Bool {
        guard let deckID else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            try await deckClient.setNewLimit(deckID, perDay)
            save()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
