//
//  StudyDigest.swift
//  StatsFeature
//

import AnkiKit
import AppCore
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
        var isHighYield: Set<StepExam> = []
        var questions: [Question] = []
        var banks: Set<QuestionBank> = []
        var tracks: Set<MedicalTrack> = []
    }

    let data: StudyData
    private(set) var facts: [Facts] = []
    private(set) var topics: [MedicalSorter.Topic] = []
    /// How many notes AnKing made for Step 1, and how many of them it rated.
    /// Old copies of the deck have fewer ratings.
    private(set) var step1Notes = 0
    private(set) var ratedNotes = 0

    init(_ data: StudyData) {
        self.data = data
        var sorter = MedicalSorter()
        let meanings = data.tags.map { sorter.read($0) }
        let tracks = data.tags.map(MedicalTrack.init(tag:))
        let banks = data.tags.map(Self.bank(of:))
        let questions = zip(data.tags, banks).map { tag, bank in bank.flatMap { Self.question(in: tag, bank: $0) } }
        let highYield = data.tags.map(Self.highYieldExam(of:))
        let isStep1 = data.tags.map { $0.hasPrefix("#AK_Step1") }
        let isRating = data.tags.map { $0.contains("HighYield::") }

        // The cards of a note can be in several decks; the first one names it.
        var deckOfNote = [Int?](repeating: nil, count: data.notes.count)
        for card in data.cards where deckOfNote[card.note] == nil { deckOfNote[card.note] = card.deck }

        var places: [String: Int] = [:]
        facts.reserveCapacity(data.notes.count)
        for (note, deck) in zip(data.notes, deckOfNote) {
            let deckName = deck.map { data.decks[$0] } ?? ""
            let sorted = sorter.sort(note.tags.lazy.compactMap { meanings[$0] }, deckName: deckName)
            var fact = Facts(systems: sorted.systems)
            fact.isHighYield = Set(note.tags.compactMap { highYield[$0] })
            if note.tags.contains(where: { isStep1[$0] }) {
                step1Notes += 1
                if note.tags.contains(where: { isRating[$0] }) { ratedNotes += 1 }
            }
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

    /// The exam a tag marks its notes as high yield for. The AnKing team rated
    /// cards for Step 1 only, from 1 to 5, and calls 1 and 2 high yield; 3 is
    /// for cards to learn for a while and then suspend. For Step 2 and 3 there
    /// are the tags of the NBME's practice exams, and of the cases (CCS) that
    /// only Step 3 has.
    private static func highYieldExam(of tag: String) -> StepExam? {
        if tag.contains("HighYield::1-") || tag.contains("HighYield::2-") { return .step1 }
        if tag.hasPrefix("#AK_Step2"), tag.contains("::#NBME") || tag.contains("::#CMS::") { return .step2 }
        if tag.hasPrefix("#AK_Step3"), tag.contains("::#NBME") || tag.contains("::#UWorld::CCS") { return .step3 }
        return nil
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
