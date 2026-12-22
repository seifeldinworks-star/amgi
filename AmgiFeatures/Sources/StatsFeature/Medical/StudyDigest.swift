//
//  StudyDigest.swift
//  StatsFeature
//

import AnkiKit
import Foundation

/// The whole collection sorted by system, topic and question. Sorting takes a
/// moment; counting any period from it afterwards does not.
struct StudyDigest: Sendable {
    struct Question: Hashable, Sendable {
        let bank: QuestionBank
        let id: String
    }

    /// What the tags of one note say.
    struct Facts: Sendable {
        var systems: [MedicalSystem] = []
        /// Places in `topics`.
        var topics: [Int] = []
        var isHighYield = false
        var questions: [Question] = []
        var banks: Set<QuestionBank> = []
        var tracks: Set<MedicalTrack> = []
    }

    let data: StudyData
    private(set) var facts: [Facts] = []
    private(set) var topics: [MedicalSorter.Topic] = []

    init(_ data: StudyData) {
        self.data = data
        var sorter = MedicalSorter()
        let meanings = data.tags.map { sorter.read($0) }
        let tracks = data.tags.map(MedicalTrack.init(tag:))
        let banks = data.tags.map(Self.bank(of:))
        let questions = zip(data.tags, banks).map { tag, bank in bank.flatMap { Self.question(in: tag, bank: $0) } }
        let isHighYield = data.tags.map { $0.contains("Yield::1-") || $0.contains("Yield::3-") }

        // The cards of a note can be in several decks; the first one names it.
        var deckOfNote = [Int?](repeating: nil, count: data.notes.count)
        for card in data.cards where deckOfNote[card.note] == nil { deckOfNote[card.note] = card.deck }

        var places: [String: Int] = [:]
        facts.reserveCapacity(data.notes.count)
        for (note, deck) in zip(data.notes, deckOfNote) {
            let deckName = deck.map { data.decks[$0] } ?? ""
            let sorted = sorter.sort(note.tags.lazy.compactMap { meanings[$0] }, deckName: deckName)
            var fact = Facts(systems: sorted.systems)
            fact.isHighYield = note.tags.contains { isHighYield[$0] }
            fact.questions = note.tags.compactMap { questions[$0] }
            fact.banks = Set(note.tags.compactMap { banks[$0] })
            fact.tracks = MedicalTrack.tracks(tags: note.tags.lazy.compactMap { tracks[$0] }, deckName: deckName)

            // What is no medicine is counted by deck.
            let named = sorted.systems.isEmpty && !deckName.isEmpty
                ? [MedicalSorter.Topic(name: DeckName.last(deckName), systems: [])] : sorted.topics
            for topic in named {
                // First Aid, AnKing and the rest often use the same name.
                let key = topic.name.lowercased()
                if let known = places[key] {
                    topics[known] = .init(name: topics[known].name, systems: topics[known].systems.union(topic.systems))
                    if !fact.topics.contains(known) { fact.topics.append(known) }
                } else {
                    places[key] = topics.count
                    fact.topics.append(topics.count)
                    topics.append(topic)
                }
            }
            facts.append(fact)
        }
    }

    private static func bank(of tag: String) -> QuestionBank? {
        guard tag.contains("::#") || tag.hasPrefix("#") else { return nil }
        return QuestionBank.sources(in: [tag]).first?.bank
    }

    /// The banks that number their questions, without their self-assessments.
    private static func question(in tag: String, bank: QuestionBank) -> Question? {
        guard bank == .uworld || bank == .amboss, let id = bank.id(in: tag), bank.ids(in: id) == [id] else { return nil }
        return Question(bank: bank, id: id)
    }
}
