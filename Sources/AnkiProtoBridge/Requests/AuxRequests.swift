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
    /// `weights` predicts them better than FSRS. Only reads.
    public static func engineDuel(weights: String) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.engineDuel,
            encode: { try JSONEncoder().encode(RwkvRequest(weights: weights)) },
            decode: {
                let response = try JSONDecoder().decode(EngineDuelResponse.self, from: $0)
                return EngineDuel(
                    predictions: response.predictions, days: response.days,
                    known: .init(response.known), dates: .init(response.dates),
                    comingBack: response.comingBack, sure: response.sure, isFsrsOn: response.isFsrsOn,
                    recall: Dictionary(zip(response.cards.map { CardID($0) }, response.recall)) { $1 }
                )
            }
        )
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
    /// dates from then on. Takes seconds the first time and after a sync.
    public static func startRwkv(weights: String) -> Self {
        Self(
            serviceId: ServiceID.aux,
            methodId: AuxMethod.startRwkv,
            encode: { try JSONEncoder().encode(RwkvRequest(weights: weights)) },
            decode: { _ in () }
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
    let cards: [Double]?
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
                    perCard: times.cards.map { .init(new: $0[0], learning: $0[1], review: $0[2]) },
                    secondsToday: times.today
                )
            }
        )
    }
}
