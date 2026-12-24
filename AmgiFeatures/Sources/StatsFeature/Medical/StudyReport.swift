//
//  StudyReport.swift
//  StatsFeature
//

import AnkiKit
import AppCore
import Foundation
import StatsCharts

/// The numbers of a group of cards.
struct StudyTally: Equatable, Sendable {
    var cards = 0
    /// Seen at least once.
    var started = 0
    /// Started, but suspended, so they do not come back.
    var paused = 0
    var due = 0
    var mature = 0
    /// Forgotten again and again.
    var hard = 0
    var step1 = HighYield()
    var step2 = HighYield()
    var step3 = HighYield()
    /// How many cards the user would know right now, added up from the chances.
    var known = 0.0

    /// Answers at least a day after the one before: Anki's true retention.
    var tests = 0
    var passed = 0
    /// The same for the period before this one.
    var earlierTests = 0
    var earlierPassed = 0
    var answers = 0
    var seconds = 0.0

    /// How often the user still knew a card when it came back.
    var retention: Double? { tests > 0 ? Double(passed) / Double(tests) : nil }
    /// The share of the started cards the user would know right now.
    var recall: Double? { started > 0 ? known / Double(started) : nil }
    /// The share of all the cards, so what was never seen counts as unknown.
    var mastery: Double { cards > 0 ? known / Double(cards) : 0 }

    /// The cards that matter most for one exam.
    struct HighYield: Equatable, Sendable {
        var cards = 0
        var started = 0

        var unseen: Int { cards - started }
    }

    func highYield(for exam: StepExam) -> HighYield {
        switch exam {
        case .step1: step1
        case .step2: step2
        case .step3: step3
        }
    }

    var secondsPerAnswer: Double? { answers > 0 ? seconds / Double(answers) : nil }

    /// Too few answers say more about chance than about knowledge.
    static let testsToJudge = 20
    static let testsToJudgeTopic = 8
    static let lapsesOfHardCard = 4
    /// Below this a system or topic needs work.
    static let goodRetention = 0.85
    /// Below this a card is fading.
    static let fadingRecall = 0.7

    var isJudged: Bool { tests >= Self.testsToJudge }

    /// How much better than in the period before.
    var change: Double? {
        guard isJudged, earlierTests >= Self.testsToJudge, let retention else { return nil }
        return retention - Double(earlierPassed) / Double(earlierTests)
    }

    /// The retention pulled towards `usual` when there are few answers, so that
    /// three bad answers do not outrank fifty.
    func fairRetention(usual: Double) -> Double {
        let weight = Double(Self.testsToJudgeTopic)
        return (Double(passed) + usual * weight) / (Double(tests) + weight)
    }
}

/// A named group of cards the user can look into and study.
struct StudyGroup: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    var systems: [MedicalSystem] = []
    var tally = StudyTally()
    /// Places in the cards of the collection.
    var cards: [Int] = []
}

/// What the user did in one period and one track, by system, topic and question.
struct StudyReport: Sendable {
    struct Question: Equatable, Sendable {
        let question: StudyDigest.Question
        let systems: [MedicalSystem]
        let tally: StudyTally
        let cards: [Int]

        /// The user would know most of what it asks.
        var isReady: Bool { tally.mastery >= 0.8 }
    }

    let digest: StudyDigest
    let days: Int
    private(set) var all = StudyGroup(id: "all", name: "")
    private(set) var systems: [MedicalSystem: StudyGroup] = [:]
    private(set) var topics: [StudyGroup] = []
    private(set) var questions: [Question] = []
    private(set) var banks: [QuestionBank: StudyGroup] = [:]
    /// What each card of the collection adds to its groups.
    private var single: [StudyTally]
    private var systemsOfQuestion: [StudyDigest.Question: [MedicalSystem]] = [:]

    init(_ digest: StudyDigest, track: MedicalTrack?, period: StatsPeriod) {
        self.digest = digest
        days = period.days
        let data = digest.data

        // The answers of each card first, so that a card in five groups is read once.
        single = [StudyTally](repeating: StudyTally(), count: data.cards.count)
        for review in data.reviews {
            if review.daysAgo < days {
                single[review.card].answers += 1
                single[review.card].seconds += review.seconds
            }
            guard review.isTest else { continue }
            if review.daysAgo < days {
                single[review.card].tests += 1
                if review.isCorrect { single[review.card].passed += 1 }
            } else if review.daysAgo < 2 * days {
                single[review.card].earlierTests += 1
                if review.isCorrect { single[review.card].earlierPassed += 1 }
            }
        }

        topics = digest.topics.enumerated().map { index, topic in
            StudyGroup(
                id: "topic-\(index)", name: topic.name, systems: MedicalSystem.allCases.filter(topic.systems.contains)
            )
        }
        for system in MedicalSystem.allCases { systems[system] = StudyGroup(id: system.rawValue, name: "") }
        var asked: [StudyDigest.Question: [Int]] = [:]
        for (index, card) in data.cards.enumerated() {
            let facts = digest.facts[card.note]
            if let track, !facts.tracks.contains(track) { continue }
            single[index].count(card, isHighYield: facts.isHighYield)
            all.add(single[index], card: index)
            for system in facts.systems { systems[system]?.add(single[index], card: index) }
            for topic in facts.topics { topics[topic].add(single[index], card: index) }
            for bank in facts.banks {
                banks[bank, default: StudyGroup(id: bank.rawValue, name: bank.rawValue)].add(single[index], card: index)
            }
            for question in facts.questions { asked[question, default: []].append(index) }
        }
        topics.removeAll { $0.cards.isEmpty }
        questions = asked.map { question, cards in
            var tally = StudyTally()
            var votes: [MedicalSystem: Int] = [:]
            for card in cards {
                tally += single[card]
                for system in digest.facts[data.cards[card].note].systems { votes[system, default: 0] += 1 }
            }
            return Question(
                question: question,
                systems: MedicalSystem.allCases.filter { 2 * votes[$0, default: 0] >= max(1, cards.count) },
                tally: tally, cards: cards
            )
        }
        systemsOfQuestion = Dictionary(uniqueKeysWithValues: questions.map { ($0.question, $0.systems) })
    }

    // MARK: - What to improve

    /// The systems the user forgets most, the worst first.
    var weakestSystems: [(system: MedicalSystem, group: StudyGroup)] {
        let usual = all.tally.retention ?? 0
        return MedicalSystem.allCases.compactMap { system in
            guard let group = systems[system], group.tally.isJudged,
                  group.tally.retention ?? 1 < StudyTally.goodRetention else { return nil }
            return (system, group)
        }
        .sorted { $0.group.tally.fairRetention(usual: usual) < $1.group.tally.fairRetention(usual: usual) }
    }

    /// The topics the user forgets most. Two books name the same cards
    /// differently, so a topic whose cards are already listed is left out.
    func weakestTopics(in system: MedicalSystem? = nil, limit: Int) -> [StudyGroup] {
        let usual = (system.flatMap { systems[$0] } ?? all).tally.retention ?? 0
        let weak = topics.filter { topic in
            topic.tally.tests >= StudyTally.testsToJudgeTopic
                && topic.tally.retention ?? 1 < StudyTally.goodRetention
                && system.map(topic.systems.contains) ?? true
        }
        return Self.distinct(
            weak.sorted { $0.tally.fairRetention(usual: usual) < $1.tally.fairRetention(usual: usual) }, limit: limit
        )
    }

    /// The topics with the most high-yield cards the user has never seen.
    func unseenHighYield(for exam: StepExam, in system: MedicalSystem? = nil, limit: Int) -> [StudyGroup] {
        func unseen(_ topic: StudyGroup) -> Int { topic.tally.highYield(for: exam).unseen }
        let open = topics.filter { unseen($0) > 0 && (system.map($0.systems.contains) ?? true) }
        return Self.distinct(open.sorted { (unseen($1), $0.name) < (unseen($0), $1.name) }, limit: limit)
    }

    private static func distinct(_ topics: [StudyGroup], limit: Int) -> [StudyGroup] {
        var listed: Set<Int> = [], chosen: [StudyGroup] = []
        for topic in topics where chosen.count < limit {
            let known = topic.cards.count(where: listed.contains)
            guard 2 * known <= topic.cards.count else { continue }
            listed.formUnion(topic.cards)
            chosen.append(topic)
        }
        return chosen
    }

    /// Learned once, and by now probably forgotten.
    func fading(name: String) -> StudyGroup {
        group(id: "fading", name: name, cards: all.cards.filter {
            digest.data.cards[$0].recall.map { $0 < StudyTally.fadingRecall } ?? false
        })
    }

    func hard(name: String) -> StudyGroup {
        group(id: "hard", name: name, cards: all.cards.filter { single[$0].hard > 0 })
    }

    func group(id: String, name: String, cards: [Int]) -> StudyGroup {
        var group = StudyGroup(id: id, name: name)
        for card in cards { group.add(single[card], card: card) }
        return group
    }

    /// The cards of a group from an earlier report, as they are now.
    func recounted(_ old: StudyGroup, from report: StudyReport) -> StudyGroup {
        let ids = Set(old.cards.map { report.digest.data.cards[$0].id })
        var new = group(
            id: old.id, name: old.name, cards: digest.data.cards.indices.filter { ids.contains(digest.data.cards[$0].id) }
        )
        new.systems = old.systems
        return new
    }

    /// The questions the user got wrong whose cards they would still not know.
    /// Those they had been sure of come first: a mistake nobody suspects stays.
    func missed(in log: QuestionLog) -> [Question] {
        func rank(_ question: Question) -> (Int, Double, String) {
            let answer = log.answer(bank: question.question.bank, question: question.question.id)
            return (answer?.wasSure == true ? 0 : 1, question.tally.mastery, question.question.id)
        }
        return questions.filter {
            log.answer(bank: $0.question.bank, question: $0.question.id)?.isCorrect == false && !$0.isReady
        }
        .sorted { rank($0) < rank($1) }
    }

    /// The systems of a solved question: those of its cards, or else the one
    /// the user chose for it.
    func systems(of solved: QuestionLog.Solved) -> [MedicalSystem] {
        let known = systemsOfQuestion[.init(bank: solved.bank, id: solved.question)] ?? []
        return known.isEmpty ? [solved.answer.system].compactMap(\.self) : known
    }

    // MARK: - Cards of a group

    /// The cards that help most: seen ones the user is about to lose, then new
    /// ones, in both cases the high-yield ones first. One card of each note:
    /// Anki shows the others on another day anyway.
    func cardsToStudy(_ cards: [Int], for exam: StepExam, limit: Int = 50) -> [StudyData.Card] {
        func rank(_ index: Int) -> (Int, Double, Int) {
            let card = digest.data.cards[index]
            let isHighYield = digest.facts[card.note].isHighYield.contains(exam)
            guard card.isStarted else { return (isHighYield ? 2 : 4, 0, index) }
            let recall = card.recall ?? 0
            guard recall < 0.9 else { return (5, recall, index) }
            return (isHighYield ? 0 : 1, recall, index)
        }
        var notes: Set<Int> = []
        let ranked = cards.map(rank).sorted(by: <).map { digest.data.cards[$0.2] }
        return Array(ranked.filter { notes.insert($0.note).inserted }.prefix(limit))
    }

    /// Finds the notes of these cards in the browser.
    func search(of cards: [Int]) -> String {
        let notes = Set(cards.map { digest.data.cards[$0].note }).sorted()
        return "nid:" + notes.map { String(digest.data.notes[$0].id.rawValue) }.joined(separator: ",")
    }

    /// The cards of one system that each question bank covers.
    func banks(in system: MedicalSystem) -> [QuestionBank: StudyGroup] {
        let cards = Set(systems[system]?.cards ?? [])
        return banks.compactMapValues { bank in
            let shared = bank.cards.filter(cards.contains)
            return shared.isEmpty ? nil : group(id: bank.id, name: bank.name, cards: shared)
        }
    }

    struct Moment: Identifiable, Equatable, Sendable {
        let daysAgo: Int
        let retention: Double
        let tests: Int

        var id: Int { daysAgo }
    }

    /// The retention of these cards over the period, in up to twelve steps.
    /// Steps with hardly an answer are left out.
    func history(of cards: [Int]) -> [Moment] {
        let cards = Set(cards)
        let tests = digest.data.reviews.filter { $0.isTest && $0.daysAgo < days && cards.contains($0.card) }
        guard let first = tests.map(\.daysAgo).max(), first > 0 else { return [] }
        let step = max(1, (first + 12) / 12)
        return Dictionary(grouping: tests) { $0.daysAgo / step }.compactMap { place, tests in
            guard tests.count >= 5 else { return nil }
            return Moment(
                daysAgo: place * step, retention: Double(tests.count(where: \.isCorrect)) / Double(tests.count),
                tests: tests.count
            )
        }
        .sorted { $0.daysAgo > $1.daysAgo }
    }
}

// MARK: - Adding up

extension StudyTally {
    fileprivate mutating func count(_ card: StudyData.Card, isHighYield: Set<StepExam>) {
        cards = 1
        step1.cards = isHighYield.contains(.step1) ? 1 : 0
        step2.cards = isHighYield.contains(.step2) ? 1 : 0
        step3.cards = isHighYield.contains(.step3) ? 1 : 0
        guard card.isStarted else { return }
        started = 1
        step1.started = step1.cards
        step2.started = step2.cards
        step3.started = step3.cards
        paused = card.isSuspended ? 1 : 0
        due = card.isDue && !card.isSuspended ? 1 : 0
        mature = card.interval >= 21 ? 1 : 0
        hard = card.lapses >= Self.lapsesOfHardCard ? 1 : 0
        known = card.recall ?? 0
    }

    fileprivate static func += (sum: inout StudyTally, one: StudyTally) {
        sum.cards += one.cards
        sum.started += one.started
        sum.paused += one.paused
        sum.due += one.due
        sum.mature += one.mature
        sum.hard += one.hard
        sum.step1.cards += one.step1.cards
        sum.step1.started += one.step1.started
        sum.step2.cards += one.step2.cards
        sum.step2.started += one.step2.started
        sum.step3.cards += one.step3.cards
        sum.step3.started += one.step3.started
        sum.known += one.known
        sum.tests += one.tests
        sum.passed += one.passed
        sum.earlierTests += one.earlierTests
        sum.earlierPassed += one.earlierPassed
        sum.answers += one.answers
        sum.seconds += one.seconds
    }
}

extension StudyGroup {
    fileprivate mutating func add(_ one: StudyTally, card: Int) {
        tally += one
        cards.append(card)
    }
}
