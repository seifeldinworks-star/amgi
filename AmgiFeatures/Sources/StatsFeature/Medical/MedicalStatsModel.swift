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
    private(set) var isLoading = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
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
                sorted = await Self.sort(try await statsClient.studyData())
                try Task.checkCancellation()
                digest = (query.generation, sorted)
            }
            let counted = await Self.count(sorted, track: query.track, period: query.period)
            try Task.checkCancellation()
            report = counted
            loaded = query
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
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
