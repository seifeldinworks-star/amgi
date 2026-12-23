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
/// high-yield cards fill what is left.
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

    /// - Parameters:
    ///   - report: everything, whatever track and period the user looks at.
    ///   - minutes: for the whole day.
    ///   - canWait: whether being sure of a card has proven right.
    init(_ report: StudyReport, log: QuestionLog, exam: StepExam, minutes: Int, canWait: Bool) {
        let data = report.digest.data
        let today = data.reviews.filter { $0.daysAgo == 0 }
        let left = Double(minutes) * 60 - today.reduce(0) { $0 + $1.seconds }
        minutesDone = Int((today.reduce(0) { $0 + $1.seconds } / 60).rounded())
        let room = Int((left / Self.secondsPerCard(data.reviews)).rounded())

        // Got wrong last time, or due again on the day it was answered.
        let latest = Dictionary(data.reviews.map { ($0.card, $0) }, uniquingKeysWith: { $1 })
        let learning = latest.values
            .filter {
                let card = data.cards[$0.card]
                return card.isDue && !card.isSuspended && ($0.daysAgo == 0 || !$0.isCorrect)
            }
            .sorted { ($0.daysAgo, $0.card) < ($1.daysAgo, $1.card) }.map(\.card)
        let missed = report.missed(in: log).flatMap(\.cards).filter {
            !data.cards[$0].isStarted || data.cards[$0].recall ?? 0 < StudyTally.fadingRecall
        }
        let new = report.unseenHighYield(for: exam, limit: 5).flatMap(\.cards).filter {
            !data.cards[$0].isStarted && report.digest.facts[data.cards[$0].note].isHighYield.contains(exam)
        }

        // The other cards of a note wait for another day, as in Anki.
        var notes = Set(today.map { data.cards[$0.card].note })
        let elsewhere = notes.union((learning + missed).map { data.cards[$0].note })
        var due: [Int] = [], forgotten: [Int] = []
        for (index, card) in data.cards.enumerated() where card.isStarted && !elsewhere.contains(card.note) {
            if card.isDue, !card.isSuspended {
                let isSure = canWait && card.recall ?? 0 >= EngineDuel.Sure.chance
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
        for (part, index) in learning.map({ (Part.due, $0) }) + inTurn + new.map({ (Part.new, $0) }) {
            guard cards.count < room else { break }
            let card = data.cards[index]
            guard notes.insert(card.note).inserted else { continue }
            cards.append(card)
            counts[part, default: 0] += 1
        }
        forgottenLeft = forgotten.count - counts[.forgotten, default: 0]
    }

    /// What a card takes on one day, with every answer it needs, from all the
    /// days so far. The plan is made again after each session, so a wrong guess
    /// evens out over the day.
    static func secondsPerCard(_ reviews: [StudyData.Review]) -> Double {
        let sittings = Set(reviews.map { [$0.card, $0.daysAgo] }).count
        guard sittings >= StudyTally.testsToJudge else { return 25 }
        return max(5, reviews.reduce(0) { $0 + $1.seconds } / Double(sittings))
    }
}
