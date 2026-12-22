//
//  MedicalStatsModel.swift
//  StatsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import StatsCharts

/// What the user has done in one medical system.
struct SystemStats: Equatable, Identifiable {
    let system: MedicalSystem
    var cards = 0
    /// Seen at least once.
    var started = 0
    var mature = 0
    var answers = 0
    var correct = 0

    var id: MedicalSystem { system }
    var accuracy: Double? { answers > 0 ? Double(correct) / Double(answers) : nil }

    /// Too few answers say more about chance than about knowledge.
    static let answersToJudge = 20
}

extension SystemStats {
    init(system: MedicalSystem, graphs: GraphsSnapshot) {
        let counts = graphs.cardCounts.includingInactive
        // The engine read only the reviews of the period.
        let buttons = graphs.buttons.allTime
        let groups = [buttons.learning, buttons.young, buttons.mature]
        let answers = groups.joined().reduce(0, +)
        let again = groups.compactMap(\.first).reduce(0, +)
        self.init(
            system: system, cards: counts.total, started: counts.total - counts.newCards, mature: counts.mature,
            answers: answers, correct: answers - again
        )
    }
}

@Observable
@MainActor
final class MedicalStatsModel {
    /// nil is everything.
    var track: MedicalTrack?
    var period: StatsPeriod = .all
    private(set) var rows: [SystemStats] = []
    private(set) var log = QuestionLog()
    private(set) var isLoading = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.questionLogClient) private var questionLogClient
    @ObservationIgnored private var loaded: Query?
    @ObservationIgnored private var kept: [Query: [SystemStats]] = [:]

    struct Query: Hashable {
        let generation: Int
        let track: MedicalTrack?
        let period: StatsPeriod
    }

    func query(at generation: Int) -> Query { Query(generation: generation, track: track, period: period) }

    /// Sorting the whole collection takes the engine a moment for each system,
    /// so the rows appear one by one and are kept until the collection changes.
    func load(_ query: Query) async {
        guard loaded != query else { return }
        kept = kept.filter { $0.key.generation == query.generation }
        if let known = kept[query] {
            rows = known
            loaded = query
            return
        }
        isLoading = true
        defer { isLoading = false }
        // A refresh keeps the old numbers until the new ones are in.
        let isRefresh = loaded?.track == query.track && loaded?.period == query.period
        loaded = nil
        if !isRefresh { rows = [] }
        var fresh: [SystemStats] = []
        do {
            for system in MedicalSystem.allCases {
                let graphs = try await statsClient.fetchGraphs(search(system, track: query.track), query.period.days)
                try Task.checkCancellation()
                fresh.append(SystemStats(system: system, graphs: graphs))
                if !isRefresh { rows = fresh }
            }
            rows = fresh
            kept[query] = fresh
            loaded = query
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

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

    /// The systems the user gets wrong most often.
    var weakest: [SystemStats] {
        let judged = rows.filter { $0.answers >= SystemStats.answersToJudge }
        return Array(judged.sorted { ($0.accuracy ?? 1) < ($1.accuracy ?? 1) }.prefix(3))
    }

    func search(_ system: MedicalSystem, track: MedicalTrack?) -> String {
        [system.search, track?.search].compactMap(\.self).joined(separator: " ")
    }
}
