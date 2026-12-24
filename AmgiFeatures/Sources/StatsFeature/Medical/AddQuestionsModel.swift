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
    /// Where the cards go. Nil leaves them in their decks.
    var deckID: DeckID?

    private(set) var found = Found()
    /// They stay after saving, to be studied.
    private(set) var cards = Cards()
    private(set) var decks: [DeckInfo] = []
    /// What was added last, until something else is chosen.
    private var added: (cards: [CardID], deck: DeckID?, count: Int)?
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

    /// The cards made from what was pasted, by note.
    struct Cards: Equatable {
        /// Finds them again.
        var search = ""
        var notes: [Note] = []
        /// Everything found is chosen until it is unticked.
        var unticked: Set<NoteID> = []
        /// Pasted questions that no card was made from.
        var questionsWithoutCards = 0

        struct Note: Equatable, Identifiable {
            let record: NoteRecord
            let cards: [CardID]
            var suspended: [CardID]

            var id: NoteID { record.id }
        }

        var chosen: [Note] { notes.filter { !unticked.contains($0.id) } }
        var ids: [CardID] { chosen.flatMap(\.cards) }
        var suspended: [CardID] { chosen.flatMap(\.suspended) }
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

    /// The picker works with names.
    var deckName: String? {
        get { decks.first { $0.id == deckID }?.name }
        set { deckID = decks.first { $0.name == newValue }?.id }
    }

    /// The cards that Add Cards would change.
    var toAdd: [CardID] {
        if addedCount != nil { return [] }
        return deckID == nil ? cards.suspended : cards.ids
    }

    /// How many cards were just added, while that is still what is chosen.
    var addedCount: Int? {
        guard let added, added.deck == deckID, added.cards == cards.ids, cards.suspended.isEmpty else { return nil }
        return added.count
    }

    func loadDecks() async {
        do { decks = try await deckClient.fetchTree().flattened().filter { !$0.isFiltered } }
        catch { errorMessage = error.localizedDescription }
    }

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
            var notes = try await noteClient.fetchAll(noteClient.search(search, nil))
            var questions: Set<String> = []
            if !ids.isEmpty {
                let asked = Set(ids)
                notes = notes.filter { note in
                    let own = asked.intersection(note.tags.split(separator: " ").compactMap { bank.id(in: String($0)) })
                    questions.formUnion(own)
                    return !own.isEmpty
                }
            }
            let all = try await Set(cardClient.search(search))
            let suspended = try await Set(cardClient.search("(\(search)) is:suspended"))
            var shown: [Cards.Note] = []
            for note in notes {
                let own = try await cardClient.idsOfNotes([note.id]).filter(all.contains)
                shown.append(.init(record: note, cards: own, suspended: own.filter(suspended.contains)))
            }
            try Task.checkCancellation()
            found = Found(ids: ids, systems: Self.systems(of: ids, bank: bank, in: notes))
            // Coming back from Show Notes looks up again.
            cards = Cards(
                search: search, notes: shown, unticked: cards.search == search ? cards.unticked : [],
                questionsWithoutCards: ids.count - questions.count
            )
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

    func save(correct: Bool, wasSure: Bool? = nil) async {
        guard canSave else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            var log = try await questionLogClient.load()
            for id in found.ids {
                let system = found.systems[id] ?? systemOfUnknown
                log.record(
                    .init(isCorrect: correct, date: now, system: system, wasSure: wasSure), bank: bank, question: id
                )
            }
            try await questionLogClient.save(log)
            savedCount = found.ids.count
            text = ""
            found = Found()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - The cards

    var allAreTicked: Bool { cards.unticked.isEmpty }

    func toggle(_ note: NoteID) {
        if cards.unticked.remove(note) == nil { cards.unticked.insert(note) }
    }

    func toggleAll() {
        cards.unticked = allAreTicked ? Set(cards.notes.map(\.id)) : []
    }

    /// Brings the chosen cards into the reviews, in the chosen deck.
    func add() async {
        let (ids, deck, count) = (cards.ids, deckID, toAdd.count)
        isChangingCards = true
        defer { isChangingCards = false }
        do {
            // First, so that a deck that is gone leaves everything as it was.
            if let deck { try await cardClient.setDeck(ids, deck) }
            try await unsuspend(ids)
            added = (ids, deck, count)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Puts the chosen cards into one deck of their own and returns it, so that
    /// they can be studied at once. Suspended ones come back for good.
    func study() async -> DeckID? {
        let ids = cards.ids
        isChangingCards = true
        defer { isChangingCards = false }
        do {
            try await unsuspend(ids)
            return try await deckClient.fillFilteredDeck(L("Focus Study"), ids, .leastLikelyRemembered)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func unsuspend(_ ids: [CardID]) async throws {
        let ids = Set(ids)
        let suspended = cards.notes.flatMap(\.suspended).filter(ids.contains)
        guard !suspended.isEmpty else { return }
        try await cardClient.unsuspend(suspended)
        for index in cards.notes.indices { cards.notes[index].suspended.removeAll(where: ids.contains) }
    }
}
