//
//  AuxRequests.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

// MARK: - findDuplicates

private struct FindDuplicatesResponse: Decodable {
    struct Group: Decodable {
        let notetypeId: Int64
        let value: String
        let noteIds: [Int64]

        enum CodingKeys: String, CodingKey {
            case notetypeId = "notetype_id"
            case value
            case noteIds = "note_ids"
        }
    }

    let groups: [Group]
}

extension Request where Response == [DuplicateGroup] {
    public static var findDuplicates: Self {
        .empty(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.findDuplicates,
            decode: { data in
                try JSONDecoder().decode(FindDuplicatesResponse.self, from: data)
                    .groups
                    .map {
                        DuplicateGroup(
                            notetypeID: NotetypeID($0.notetypeId),
                            value: $0.value,
                            noteIDs: $0.noteIds.map { NoteID($0) }
                        )
                    }
            }
        )
    }
}

// MARK: - mergeReviews

private struct MergeReviewsRequest: Encodable {
    let path: String
}

extension Request where Response == Void {
    /// Adds the reviews and newer card schedules of the closed collection file
    /// at `path` to the open collection, for the cards both of them have.
    public static func mergeReviews(from path: String) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.mergeReviews,
            encode: { try JSONEncoder().encode(MergeReviewsRequest(path: path)) },
            decode: { _ in () }
        )
    }
}

// MARK: - deckFileProgress

private struct DeckFileProgressRequest: Encodable {
    let path: String
    let take: Bool
}

extension Request where Response == Int {
    /// Returns how many cards here the .apkg at `path` has other progress for.
    /// With `take` it moves into the open collection.
    public static func deckFileProgress(path: String, take: Bool) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.deckFileProgress,
            encode: { try JSONEncoder().encode(DeckFileProgressRequest(path: path, take: take)) },
            decode: { try JSONDecoder().decode(Int.self, from: $0) }
        )
    }
}

// MARK: - studyData

/// The lists of numbers are flat; `study_data` in `aux.rs` has the order.
private struct StudyDataResponse: Decodable {
    let tags: [String]
    let decks: [String]
    let options: [[Int]?]
    let notes: [Int]
    let cards: [Int]
    let reviews: [Int]
}

extension StudyData {
    fileprivate init(_ response: StudyDataResponse) {
        self.init(tags: response.tags, decks: response.decks)
        for case let (deck, numbers?) in response.options.enumerated() {
            options[deck] = DeckOptions(
                newLimit: numbers[0], reviewLimit: numbers[1], desiredRetention: Double(numbers[2]) / 1000
            )
        }

        var place = 0
        while place < response.notes.count {
            let tags = (place + 2)..<(place + 2 + response.notes[place + 1])
            notes.append(Note(id: NoteID(Int64(response.notes[place])), tags: response.notes[tags]))
            place = tags.upperBound
        }
        let cardSize = 9, reviewSize = 5
        cards.reserveCapacity(response.cards.count / cardSize)
        for start in stride(from: 0, to: response.cards.count, by: cardSize) {
            let card = response.cards[start..<(start + cardSize)]
            cards.append(Card(
                id: CardID(Int64(card[start])), note: card[start + 1], deck: card[start + 2],
                isStarted: card[start + 3] != 0, isSuspended: card[start + 4] != 0, isDue: card[start + 5] != 0,
                interval: card[start + 6], lapses: card[start + 7],
                recall: card[start + 8] < 0 ? nil : Double(card[start + 8]) / 1000
            ))
        }
        reviews.reserveCapacity(response.reviews.count / reviewSize)
        for start in stride(from: 0, to: response.reviews.count, by: reviewSize) {
            let review = response.reviews[start..<(start + reviewSize)]
            reviews.append(Review(
                card: review[start], daysAgo: review[start + 1], isCorrect: review[start + 2] > 1,
                isTest: review[start + 3] != 0, seconds: Double(review[start + 4]) / 1000
            ))
        }
    }
}

extension Request where Response == StudyData {
    /// Reads every note, card and answer for the medical statistics.
    public static var studyData: Self {
        .empty(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.studyData,
            decode: { StudyData(try JSONDecoder().decode(StudyDataResponse.self, from: $0)) }
        )
    }
}

// MARK: - memoryTrial

private struct MemoryTrialRequest: Encodable {
    /// For each card: its id, its system and its topic.
    let cards: [[Int64]]
}

/// `response` in `memory_trial.rs` has the order of the lists.
private struct MemoryTrialResponse: Decodable {
    let predictions: Int
    let days: Int
    let gain: [Double]
    let gainFromGroups: [Double]
    let weakest: MemoryTrial.Weakest
    let checks: [Bool]
    let verdict: MemoryTrial.Verdict
    let systems: [MemoryTrial.Standing?]
    let topics: [MemoryTrial.Standing?]

    enum CodingKeys: String, CodingKey {
        case predictions, days, gain, weakest, checks, verdict, systems, topics
        case gainFromGroups = "gain_from_groups"
    }
}

extension MemoryTrial {
    fileprivate init(_ response: MemoryTrialResponse) {
        self.init(
            predictions: response.predictions, days: response.days,
            gain: Gain(response.gain), gainFromGroups: Gain(response.gainFromGroups), weakest: response.weakest,
            checks: Checks(
                isEnough: response.checks[0], isBetter: response.checks[1],
                isSteady: response.checks[2], isFromGroups: response.checks[3]
            ),
            verdict: response.verdict, systems: response.systems, topics: response.topics
        )
    }
}

extension MemoryTrial.Gain {
    fileprivate init(_ numbers: [Double]) {
        self.init(share: numbers[0], low: numbers[1], high: numbers[2])
    }
}

extension Request where Response == MemoryTrial {
    /// Tests on the past answers of these cards whether systems and topics
    /// would help FSRS. Only reads.
    public static func memoryTrial(of cards: [MemoryTrial.Card]) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.memoryTrial,
            encode: {
                try JSONEncoder().encode(MemoryTrialRequest(cards: cards.map {
                    [$0.id.rawValue, Int64($0.system), Int64($0.topic)]
                }))
            },
            decode: { MemoryTrial(try JSONDecoder().decode(MemoryTrialResponse.self, from: $0)) }
        )
    }
}

// MARK: - engineDuel

private struct RwkvRequest: Encodable {
    let weights: String
    let memory: String
}

/// `response` in `rwkv.rs` has the order of the lists.
private struct EngineDuelResponse: Decodable {
    struct Contest: Decodable {
        let gain: [Double]
        let periods: [Double]
        let checks: [Bool]
        let verdict: MemoryTrial.Verdict
    }

    let predictions: Int
    let days: Int
    let known: Contest
    let dates: Contest
    let comingBack: EngineDuel.ComingBack
    let sure: EngineDuel.Sure
    let promises: EngineDuel.Promises
    let isFsrsOn: Bool
    let cards: [Int64]
    let recall: [Double]
}

extension EngineDuel.Contest {
    fileprivate init(_ response: EngineDuelResponse.Contest) {
        self.init(
            gain: .init(response.gain), periods: response.periods,
            checks: .init(
                isEnough: response.checks[0], isBetter: response.checks[1],
                isSteady: response.checks[2], isCurrent: response.checks[3]
            ),
            verdict: response.verdict
        )
    }
}

extension Request where Response == EngineDuel {
    /// Tests on all past answers whether the RWKV network in the file at
    /// `weights` predicts them better than FSRS. Changes nothing in the
    /// collection. What the network learned is kept in the file `memory`, which
    /// makes the next time much faster.
    ///
    /// Works beside all other requests, and so fails if the collection is
    /// closed meanwhile.
    public static func engineDuel(weights: String, memory: String) -> Self {
        var request = Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.engineDuel,
            encode: { try JSONEncoder().encode(RwkvRequest(weights: weights, memory: memory)) },
            decode: {
                let response = try JSONDecoder().decode(EngineDuelResponse.self, from: $0)
                return EngineDuel(
                    predictions: response.predictions, days: response.days,
                    known: .init(response.known), dates: .init(response.dates),
                    comingBack: response.comingBack, sure: response.sure, promises: response.promises,
                    isFsrsOn: response.isFsrsOn,
                    recall: Dictionary(zip(response.cards.map { CardID($0) }, response.recall)) { $1 }
                )
            }
        )
        request.bypassesLock = true
        return request
    }
}

// MARK: - RWKV at work

private struct RwkvStatesRequest: Encodable {
    let weights: String
    let card: Int64
    let taken: UInt32?
}

extension Request where Response == Void {
    /// Lets the RWKV network go through all past answers, so that it can set
    /// dates from then on. Takes seconds the first time, and works beside all
    /// other requests like `engineDuel`.
    public static func startRwkv(weights: String, memory: String) -> Self {
        var request = Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.startRwkv,
            encode: { try JSONEncoder().encode(RwkvRequest(weights: weights, memory: memory)) },
            decode: { _ in () }
        )
        request.bypassesLock = true
        return request
    }
}

private struct RwkvCardRequest: Encodable {
    let weights: String
    let card: Int64
}

private struct RwkvCardResponse: Decodable {
    struct Curve: Decodable {
        let since: Double
        let lasts: Double
        let span: Double
        let recall: [Double]
    }

    let recall: Double?
    let curve: Curve?
    let dateBy: RwkvCard.Engine?
}

extension Request where Response == RwkvCard? {
    /// What RWKV knows about a card. Nil while it is not ready or not proven,
    /// and for a card whose past it does not know.
    public static func rwkvCard(weights: String, cardId: CardID) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.rwkvCard,
            encode: { try JSONEncoder().encode(RwkvCardRequest(weights: weights, card: cardId.rawValue)) },
            decode: { bytes in
                guard !bytes.isEmpty else { return nil }
                let response = try JSONDecoder().decode(RwkvCardResponse.self, from: bytes)
                return RwkvCard(
                    recall: response.recall,
                    curve: response.curve.map { ForgettingCurve(lasts: $0.lasts, span: $0.span, recall: $0.recall) },
                    since: response.curve?.since, dateBy: response.dateBy
                )
            }
        )
    }
}

private struct RwkvFadingRequest: Encodable {
    let weights: String
    let cards: [Int64]
}

private struct RwkvFadingResponse: Decodable {
    struct Line: Decodable {
        let lasts: Double
        let recall: [Double]
    }

    let span: Double
    let lines: [Line]
}

extension Request where Response == [ForgettingCurve] {
    /// How fast a weak, a usual and a strong one of these cards fade, in this
    /// order. Empty unless RWKV sets the dates.
    public static func rwkvFading(weights: String, cardIds: [CardID]) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.rwkvFading,
            encode: {
                try JSONEncoder().encode(RwkvFadingRequest(weights: weights, cards: cardIds.map(\.rawValue)))
            },
            decode: { bytes in
                guard !bytes.isEmpty else { return [] }
                let response = try JSONDecoder().decode(RwkvFadingResponse.self, from: bytes)
                return response.lines.map { ForgettingCurve(lasts: $0.lasts, span: response.span, recall: $0.recall) }
            }
        )
    }
}

extension Request where Response == ReviewSchedulingStates? {
    /// What each button does to a card if RWKV sets its next date. Nil while
    /// FSRS does. Without the time an answer took, the usual one counts.
    public static func rwkvStates(weights: String, cardId: CardID, timeSpentMs: UInt32?) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.rwkvStates,
            encode: {
                try JSONEncoder().encode(
                    RwkvStatesRequest(weights: weights, card: cardId.rawValue, taken: timeSpentMs)
                )
            },
            decode: { bytes in
                bytes.isEmpty ? nil : try ReviewSchedulingStates(Anki_Scheduler_SchedulingStates(serializedBytes: bytes))
            }
        )
    }
}

// MARK: - studyTimes

private struct StudyTimesResponse: Decodable {
    /// For a new, a learning and a review card.
    let cards: [Double]
    let today: Double
}

extension Request where Response == StudyPace {
    /// How long the user's cards take, and how long they studied today.
    public static var studyPace: Self {
        .empty(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.studyTimes,
            decode: {
                let times = try JSONDecoder().decode(StudyTimesResponse.self, from: $0)
                return StudyPace(
                    perCard: .init(new: times.cards[0], learning: times.cards[1], review: times.cards[2]),
                    secondsToday: times.today
                )
            }
        )
    }
}

// MARK: - finishDeck

private struct FinishDeckRequest: Encodable {
    let deck: Int64
    let newCards: Int
    let startedToday: Int
    let limit: Int
}

private struct FinishDeckResponse: Decodable {
    struct Plan: Decodable {
        let days: Int
        let seconds: Double
    }

    let plans: [Plan]
    let usualDays: Int?
    /// The low and the high end.
    let likely: [Double]
    let settled: Bool
}

extension Request where Response == DeckFinish {
    /// How long a deck with its subdecks takes until its last new card.
    /// `newCards` leaves out the suspended ones; `limit` is that of one day.
    public static func finishDeck(_ deckId: DeckID, newCards: Int, startedToday: Int, limit: Int) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.finishDeck,
            encode: {
                try JSONEncoder().encode(
                    FinishDeckRequest(deck: deckId.rawValue, newCards: newCards, startedToday: startedToday, limit: limit)
                )
            },
            decode: {
                let response = try JSONDecoder().decode(FinishDeckResponse.self, from: $0)
                return DeckFinish(
                    plans: response.plans.map { .init(days: $0.days, seconds: $0.seconds) },
                    usualDays: response.usualDays, likely: response.likely[0]...response.likely[1], isSettled: response.settled
                )
            }
        )
    }
}

// MARK: - streak

private struct StreakRequest: Encodable {
    let totals: [Int: Int]
    let freezes: Bool
}

private struct StreakResponse: Decodable {
    let days: Int
    let frozen: Set<Int>
}

extension Request where Response == DayStreak {
    /// Counted from the answers of each day; 0 is today, -1 yesterday. With
    /// `freezes` one missed day a week is forgiven.
    public static func streak(totals: [Int: Int], freezes: Bool) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.streak,
            encode: { try JSONEncoder().encode(StreakRequest(totals: totals, freezes: freezes)) },
            decode: {
                let response = try JSONDecoder().decode(StreakResponse.self, from: $0)
                return DayStreak(days: response.days, frozen: response.frozen)
            }
        )
    }
}
