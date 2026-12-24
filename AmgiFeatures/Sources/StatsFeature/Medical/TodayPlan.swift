//
//  TodayPlan.swift
//  StatsFeature
//

import AnkiKit
import AppCore

/// The cards for today, as many as fit into the minutes the user has. What is
/// due, what was forgotten and the cards of missed questions take turns, so
/// that many due cards do not keep the suspended ones away. Cards that are
/// still being learned come first, so leaving a session early loses none. New
/// high-yield cards fill what is left. The daily limits of each deck hold for
/// all but the cards being learned and those of missed questions.
struct TodayPlan: Equatable, Sendable {
    enum Part: CaseIterable, Sendable {
        case due, forgotten, missed, new
    }

    private(set) var cards: [StudyData.Card] = []
    private(set) var counts: [Part: Int] = [:]
    /// Due cards that wait, since the engine is sure that they are known.
    private(set) var waiting = 0
    /// Forgotten cards for the sessions after this one.
    private(set) var forgottenLeft = 0
    /// Studied today, in any deck.
    let minutesDone: Int

    /// One of this many cards that could wait comes anyway. Without them nobody
    /// would notice when the engine gets it wrong.
    static let checkedOneOf: Int64 = 10

    /// Until the user's own pace is known.
    private static let usual = StudyPace.PerCard(new: 50, learning: 25, review: 25)

    /// - Parameters:
    ///   - report: everything, whatever track and period the user looks at.
    ///   - minutes: for the whole day.
    ///   - canWait: whether being sure of a card has proven right.
    ///   - decksOff: the names of the decks that the user does not study today.
    init(
        _ report: StudyReport, log: QuestionLog, exam: StepExam, minutes: Int, pace: StudyPace, canWait: Bool,
        decksOff: Set<String> = []
    ) {
        let data = report.digest.data
        let placesOff = Set(data.decks.indices.filter { decksOff.contains(data.decks[$0]) })
        func isOff(_ index: Int) -> Bool { placesOff.contains(data.cards[index].deck) }
        let today = data.reviews.filter { $0.daysAgo == 0 }
        minutesDone = Int((pace.secondsToday / 60).rounded())
        var left = Double(minutes) * 60 - pace.secondsToday
        let perCard = pace.perCard ?? Self.usual

        // Got wrong last time, or due again on the day it was answered.
        let latest = Dictionary(data.reviews.map { ($0.card, $0) }, uniquingKeysWith: { $1 })
        let learning = latest.values
            .filter {
                let card = data.cards[$0.card]
                return card.isDue && !card.isSuspended && !isOff($0.card) && ($0.daysAgo == 0 || !$0.isCorrect)
            }
            .sorted { ($0.daysAgo, $0.card) < ($1.daysAgo, $1.card) }.map(\.card)
        let missed = report.missed(in: log).flatMap(\.cards).filter {
            !isOff($0) && (!data.cards[$0].isStarted || data.cards[$0].recall ?? 0 < StudyTally.fadingRecall)
        }
        // From the five topics with the most of them.
        let new = report.unseenHighYield(for: exam, limit: .max).lazy.map { topic in
            topic.cards.filter {
                !data.cards[$0].isStarted && !isOff($0)
                    && report.digest.facts[data.cards[$0].note].isHighYield.contains(exam)
            }
        }
        .filter { !$0.isEmpty }.prefix(5).flatMap(\.self)

        // The other cards of a note wait for another day, as in Anki.
        var notes = Set(today.map { data.cards[$0.card].note })
        let elsewhere = notes.union((learning + missed).map { data.cards[$0].note })
        var due: [Int] = [], forgotten: [Int] = []
        for (index, card) in data.cards.enumerated() where card.isStarted && !elsewhere.contains(card.note) {
            if isOff(index) { continue }
            if card.isDue, !card.isSuspended {
                let sure = max(EngineDuel.Sure.chance, data.options[card.deck]?.desiredRetention ?? 0)
                let isSure = canWait && card.recall ?? 0 >= sure
                if isSure, card.id.rawValue % Self.checkedOneOf != 0 { waiting += 1 } else { due.append(index) }
            } else if let recall = card.recall, recall < StudyTally.fadingRecall {
                forgotten.append(index)
            }
        }
        func byNeed(_ cards: [Int]) -> [Int] {
            func rank(_ index: Int) -> (Int, Double, Int) {
                let card = data.cards[index]
                return (report.digest.facts[card.note].isHighYield.contains(exam) ? 0 : 1, card.recall ?? 0, index)
            }
            return cards.map(rank).sorted(by: <).map(\.2)
        }

        let parts: [(Part, [Int])] = [(.due, byNeed(due)), (.forgotten, byNeed(forgotten)), (.missed, missed)]
        let inTurn = (0..<(parts.map(\.1.count).max() ?? 0)).flatMap { turn in
            parts.compactMap { part, cards in cards.indices.contains(turn) ? (part, cards[turn]) : nil }
        }
        notes.subtract(learning.map { data.cards[$0].note })
        var limits = DailyLimits(data)
        let all = learning.map { (Part.due, $0) } + inTurn + new.map { (Part.new, $0) }
        for (place, (part, index)) in all.enumerated() {
            let card = data.cards[index]
            let isLearning = place < learning.count
            let seconds = isLearning ? perCard.learning : card.isStarted ? perCard.review : perCard.new
            guard left >= seconds / 2 else { break }
            let isFree = isLearning || part == .missed
            guard !notes.contains(card.note), limits.take(card) || isFree else { continue }
            notes.insert(card.note)
            left -= seconds
            cards.append(card)
            counts[part, default: 0] += 1
        }
        forgottenLeft = forgotten.count - counts[.forgotten, default: 0]
    }
}

/// How many cards each deck may still show today, wherever they were studied.
private struct DailyLimits {
    /// By deck.
    private var new: [Int: Int]
    private var reviews: [Int: Int]

    init(_ data: StudyData) {
        new = data.options.mapValues(\.newLimit)
        reviews = data.options.mapValues(\.reviewLimit)
        let studied = Set(data.reviews.lazy.filter { $0.daysAgo == 0 }.map(\.card))
        let old = Set(data.reviews.lazy.filter { $0.daysAgo > 0 && studied.contains($0.card) }.map(\.card))
        for index in studied { count(data.cards[index], isNew: !old.contains(index)) }
    }

    /// Counts the card and says whether there was room for it.
    mutating func take(_ card: StudyData.Card) -> Bool {
        let left = (card.isStarted ? reviews : new)[card.deck] ?? 1
        count(card, isNew: !card.isStarted)
        return left > 0
    }

    private mutating func count(_ card: StudyData.Card, isNew: Bool) {
        if isNew { new[card.deck]? -= 1 } else { reviews[card.deck]? -= 1 }
    }
}
