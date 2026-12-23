//
//  MedicalStatsModel.swift
//  StatsFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import StatsCharts

@Observable
@MainActor
final class MedicalStatsModel {
    /// nil is everything.
    var track: MedicalTrack?
    var period: StatsPeriod = .all
    /// The last one stays until the next is counted.
    private(set) var report: StudyReport?
    private(set) var log = QuestionLog()
    /// How RWKV did on the user's own answers. Nil until its file is there.
    private(set) var duel: EngineDuel?
    private(set) var isLoading = false
    var errorMessage: String?

    /// Whether the chances to know a card come from RWKV and not from FSRS.
    var usesRwkv: Bool { duel?.verdict == .passed }

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.rwkvWeightsClient) private var rwkvWeightsClient
    @ObservationIgnored @Dependency(\.questionLogClient) private var questionLogClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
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
            let sorted: StudyDigest
            if let digest, digest.generation == query.generation {
                sorted = digest.sorted
            } else {
                async let tested = testRwkv()
                let data = try await statsClient.studyData()
                let duel = await tested
                sorted = await Self.sort(data.expecting(duel?.recall ?? [:]))
                try Task.checkCancellation()
                digest = (query.generation, sorted)
                self.duel = duel
            }
            let counted = await Self.count(sorted, track: query.track, period: query.period)
            try Task.checkCancellation()
            report = counted
            loaded = query
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    // MARK: - RWKV

    /// Tested again whenever the collection has changed, so it is out by itself
    /// as soon as FSRS does better. The same if it cannot be tested.
    /// shortcut: replays all answers, about 2 seconds for 23,000 of them; keep
    /// the memories of the network once that is too slow.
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

    func loadLog() async {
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

    /// Puts the cards into one deck of their own and returns it, so that they
    /// can be studied at once. Suspended ones come back for good.
    func prepareToStudy(_ cards: [StudyData.Card], deckName: String) async -> DeckID? {
        do {
            let suspended = cards.filter(\.isSuspended).map(\.id)
            if !suspended.isEmpty { try await cardClient.unsuspend(suspended) }
            return try await deckClient.fillFilteredDeck(deckName, cards.map(\.id))
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
