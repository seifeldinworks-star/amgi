//
//  AddQuestionsModel.swift
//  StatsFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme

/// Turns pasted question numbers, or a search AMBOSS made, into the cards made
/// from them, and writes down which questions went right.
@Observable
@MainActor
final class AddQuestionsModel {
    var bank: QuestionBank = .uworld
    var text = ""
    /// For questions no card was made from, or whose cards have no system.
    var systemOfUnknown: MedicalSystem?
    var unsuspendsCards = false

    private(set) var found = Found()
    /// They stay after saving, to be studied.
    private(set) var cards = Cards()
    private(set) var isSearching = false
    private(set) var isSaving = false
    private(set) var isChangingCards = false
    private(set) var savedCount: Int?
    var errorMessage: String?

    struct Found: Equatable {
        var ids: [String] = []
        var systems: [String: MedicalSystem] = [:]

        var unknown: [String] { ids.filter { systems[$0] == nil } }

        /// How many questions each system has, the most first.
        var counts: [(system: MedicalSystem, count: Int)] {
            Dictionary(grouping: systems.values, by: \.self)
                .map { (system: $0.key, count: $0.value.count) }
                .sorted { ($1.count, $0.system.rawValue) < ($0.count, $1.system.rawValue) }
        }
    }

    /// The cards made from what was pasted.
    struct Cards: Equatable {
        /// Finds them again.
        var search = ""
        var all: [CardID] = []
        var suspended: [CardID] = []
    }

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.questionLogClient) private var questionLogClient
    @ObservationIgnored @Dependency(\.date.now) private var now

    /// Empty for a search that names cards: nobody can tell which question they
    /// were shown for.
    var ids: [String] { PastedSearch.search(in: text) == nil ? bank.ids(in: text) : [] }
    var canSave: Bool { !isSaving && !isSearching && !found.ids.isEmpty && found.ids == ids }

    func lookUp() async {
        let ids = ids, bank = bank
        guard let search = PastedSearch.search(in: text) ?? (ids.isEmpty ? nil : bank.search(ids: ids)) else {
            found = Found()
            if savedCount == nil { cards = Cards() }
            return
        }
        savedCount = nil
        isSearching = true
        defer { isSearching = false }
        do {
            let notes = try await ids.isEmpty ? [] : noteClient.fetchAll(noteClient.search(search, nil))
            let all = try await cardClient.search(search)
            let suspended = try await cardClient.search("(\(search)) is:suspended")
            try Task.checkCancellation()
            found = Found(ids: ids, systems: Self.systems(of: ids, bank: bank, in: notes))
            cards = Cards(search: search, all: all, suspended: suspended)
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
        return votes.compactMapValues(MedicalSystem.mostCommon(in:))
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
            if unsuspendsCards { try await unsuspendFound() }
            savedCount = found.ids.count
            text = ""
            found = Found()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - The cards

    func unsuspend() async {
        isChangingCards = true
        defer { isChangingCards = false }
        do { try await unsuspendFound() }
        catch { errorMessage = error.localizedDescription }
    }

    /// Puts the cards into one deck of their own and returns it, so that they
    /// can be studied at once. Suspended ones come back for good.
    func study() async -> DeckID? {
        isChangingCards = true
        defer { isChangingCards = false }
        do {
            try await unsuspendFound()
            return try await deckClient.fillFilteredDeck(L("Focus Study"), cards.all)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func unsuspendFound() async throws {
        guard !cards.suspended.isEmpty else { return }
        try await cardClient.unsuspend(cards.suspended)
        cards.suspended = []
    }
}
