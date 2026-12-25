//
//  MedicalStatsModel.swift
//  StatsFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import StatsCharts

@Observable
@MainActor
package final class MedicalStatsModel {
    /// nil is everything.
    var track: MedicalTrack?
    var period: StatsPeriod = .all
    /// The last one stays until the next is counted.
    private(set) var report: StudyReport?
    private(set) var log = QuestionLog()
    /// How RWKV did on the user's own answers. Nil until its file is there.
    private(set) var duel: EngineDuel?
    /// How fast a weak, a usual and a strong card fade by RWKV, for the deck
    /// last asked about. Empty while FSRS sets the dates.
    private(set) var fading: [ForgettingCurve] = []
    /// Counts up whenever the cards were read again.
    private(set) var version = 0
    private(set) var isLoading = false
    private(set) var today: TodayPlan?
    var errorMessage: String?

    package init() {}

    /// Whether the chances to know a card come from RWKV and not from FSRS.
    var usesRwkv: Bool { duel?.known.verdict == .passed }

    /// What is known now by RWKV, in one deck with its subdecks or in all of
    /// them. Nil while FSRS is the one to say it.
    func known(in deck: String?) -> RetrievabilityBuckets? {
        guard usesRwkv, digest != nil else { return nil }
        var known = RetrievabilityBuckets()
        for recall in cards(in: deck).compactMap(\.recall) {
            known.retrievability[Int(recall * 100), default: 0] += 1
            known.sumByCard += Float(recall)
        }
        return known
    }

    func loadFading(in deck: String?) async {
        let isAsked = duel?.dates.verdict == .passed && duel?.isFsrsOn == true
        let fading = isAsked ? await statsClient.rwkvFading(cards(in: deck).filter { $0.recall != nil }.map(\.id)) : []
        if !Task.isCancelled { self.fading = fading }
    }

    /// Of a deck and its subdecks, or all of them.
    private func cards(in deck: String?) -> [StudyData.Card] {
        guard let data = digest?.sorted.data else { return [] }
        let isAsked = data.decks.map { deck == nil || $0 == deck || $0.hasPrefix("\(deck ?? "")::") }
        return data.cards.filter { isAsked[$0.deck] }
    }

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.rwkvWeightsClient) private var rwkvWeightsClient
    @ObservationIgnored @Dependency(\.questionLogClient) private var questionLogClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored private var loaded: Query?
    @ObservationIgnored private var digest: (generation: Int, sorted: StudyDigest)?

    struct Query: Hashable {
        let generation: Int
        let track: MedicalTrack?
        let period: StatsPeriod
    }

    func query(at generation: Int) -> Query { Query(generation: generation, track: track, period: period) }

    /// Reads the collection only when it has changed. Another period or track
    /// is counted from what is known.
    func load(_ query: Query) async {
        guard loaded != query else { return }
        isLoading = true
        defer { if !Task.isCancelled { isLoading = false } }
        do {
            let sorted = try await sorted(at: query.generation)
            let counted = await Self.count(sorted, track: query.track, period: query.period)
            try Task.checkCancellation()
            report = counted
            loaded = query
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    private func sorted(at generation: Int) async throws -> StudyDigest {
        if let digest, digest.generation == generation { return digest.sorted }
        async let tested = testRwkv()
        let data = try await statsClient.studyData()
        let duel = await tested
        let sorted = await Self.sort(data.expecting(duel?.recall ?? [:]))
        try Task.checkCancellation()
        digest = (generation, sorted)
        self.duel = duel
        version += 1
        return sorted
    }

    // MARK: - Today

    /// The last plan stays until the next one is made.
    func planToday(at generation: Int, minutes: Int, exam: StepExam) async {
        do {
            let sorted = try await sorted(at: generation)
            let log = try await questionLogClient.load()
            let pace = try await statsClient.studyPace()
            let canWait = usesRwkv && duel?.sure.holds == true
            let decks = store.todayDecks
            let decksOff = decks.isEveryDeckOn ? [] : decks.namesLeftOut(in: try await store.tree())
            let plan = await Self.plan(
                sorted, log: log, exam: exam, minutes: minutes, pace: pace, canWait: canWait, decksOff: decksOff
            )
            try Task.checkCancellation()
            today = plan
        } catch is CancellationError {
            // The collection has changed, which asks for a new plan.
            return
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    @concurrent
    private static func plan(
        _ digest: StudyDigest, log: QuestionLog, exam: StepExam, minutes: Int, pace: StudyPace, canWait: Bool,
        decksOff: Set<String>
    ) async -> TodayPlan {
        TodayPlan(
            StudyReport(digest, track: nil, period: .all),
            log: log, exam: exam, minutes: minutes, pace: pace, canWait: canWait, decksOff: decksOff
        )
    }

    // MARK: - RWKV

    /// Tested again every day and when past answers have changed, so it is out
    /// by itself as soon as FSRS does better. The same if it cannot be tested.
    private func testRwkv() async -> EngineDuel? {
        guard let file = rwkvWeightsClient.file() else { return nil }
        do {
            return try await statsClient.engineDuel(file)
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
            return nil
        }
    }

    func downloadRwkv(for query: Query) async {
        await change(query) { try await self.rwkvWeightsClient.download() }
    }

    func removeRwkv(for query: Query) async {
        await change(query) { try self.rwkvWeightsClient.remove() }
    }

    private func change(_ query: Query, engine: () async throws -> Void) async {
        isLoading = true
        do {
            try await engine()
            digest = nil
            loaded = nil
            await load(query)
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    @concurrent
    private static func sort(_ data: StudyData) async -> StudyDigest { StudyDigest(data) }

    @concurrent
    private static func count(_ digest: StudyDigest, track: MedicalTrack?, period: StatsPeriod) async -> StudyReport {
        StudyReport(digest, track: track, period: period)
    }

    // MARK: - Questions

    package func loadLog() async {
        do { log = try await questionLogClient.load() }
        catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
    }

    func removeQuestion(_ question: String, bank: QuestionBank) async {
        do {
            // Read again: a sync may have brought new answers since.
            var changed = try await questionLogClient.load()
            changed.remove(bank: bank, question: question)
            try await questionLogClient.save(changed)
            log = changed
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Studying

    /// Puts the cards into one deck of their own, in this order, and returns it,
    /// so that they can be studied at once. Suspended ones come back for good.
    func prepareToStudy(_ cards: [StudyData.Card], deckName: String) async -> DeckID? {
        do {
            let suspended = cards.filter(\.isSuspended).map(\.id)
            if !suspended.isEmpty { try await cardClient.unsuspend(suspended) }
            return try await deckClient.fillFilteredDeck(deckName, cards.map(\.id), .listed)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
