//
//  AddQuestionsModel.swift
//  StatsFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation

/// Turns pasted question numbers into the cards made from them, and writes
/// down which questions went right.
@Observable
@MainActor
final class AddQuestionsModel {
    var bank: QuestionBank = .uworld
    var text = ""
    /// For questions no card was made from, or whose cards have no system.
    var systemOfUnknown: MedicalSystem?
    var unsuspendsCards = false

    private(set) var found = Found()
    private(set) var isSearching = false
    private(set) var isSaving = false
    private(set) var savedCount: Int?
    var errorMessage: String?

    struct Found: Equatable {
        var ids: [String] = []
        var systems: [String: MedicalSystem] = [:]
        var suspended: [CardID] = []

        var unknown: [String] { ids.filter { systems[$0] == nil } }

        /// How many questions each system has, the most first.
        var counts: [(system: MedicalSystem, count: Int)] {
            Dictionary(grouping: systems.values, by: \.self)
                .map { (system: $0.key, count: $0.value.count) }
                .sorted { ($1.count, $0.system.rawValue) < ($0.count, $1.system.rawValue) }
        }
    }

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.questionLogClient) private var questionLogClient
    @ObservationIgnored @Dependency(\.date.now) private var now

    var ids: [String] { bank.ids(in: text) }
    var canSave: Bool { !isSaving && !isSearching && !found.ids.isEmpty && found.ids == ids }

    func lookUp() async {
        let ids = ids, bank = bank
        guard !ids.isEmpty else {
            found = Found()
            return
        }
        savedCount = nil
        isSearching = true
        defer { isSearching = false }
        do {
            let query = bank.search(ids: ids)
            let notes = try await noteClient.fetchAll(noteClient.search(query, nil))
            let suspended = try await cardClient.search("\(query) is:suspended")
            try Task.checkCancellation()
            found = Found(ids: ids, systems: Self.systems(of: ids, bank: bank, in: notes), suspended: suspended)
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    /// The system most cards of a question are in.
    static func systems(of ids: [String], bank: QuestionBank, in notes: [NoteRecord]) -> [String: MedicalSystem] {
        let asked = Set(ids)
        var votes: [String: [MedicalSystem]] = [:]
        var sorter = MedicalSorter()
        for note in notes {
            let tags = note.tags.split(separator: " ").map(String.init)
            let questions = Set(tags.compactMap(bank.id(in:))).intersection(asked)
            guard !questions.isEmpty else { continue }
            let system = sorter.sort(tags: tags, deckName: nil).systems.first
            for question in questions { votes[question, default: []] += [system].compactMap(\.self) }
        }
        return votes.compactMapValues { systems in
            let counts = Dictionary(grouping: systems, by: \.self).mapValues(\.count)
            return MedicalSystem.allCases.filter { counts[$0] != nil }.max { counts[$0]! < counts[$1]! }
        }
    }

    func save(correct: Bool) async {
        guard canSave else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            var log = try await questionLogClient.load()
            for id in found.ids {
                let system = found.systems[id] ?? systemOfUnknown
                log.record(.init(isCorrect: correct, date: now, system: system), bank: bank, question: id)
            }
            try await questionLogClient.save(log)
            if unsuspendsCards, !found.suspended.isEmpty { try await cardClient.unsuspend(found.suspended) }
            savedCount = found.ids.count
            text = ""
            found = Found()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
