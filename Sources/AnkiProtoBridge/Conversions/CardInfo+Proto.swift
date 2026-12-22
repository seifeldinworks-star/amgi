import Foundation
package import AnkiKit
package import AnkiProto

package extension CardInfo {
    init(_ proto: Anki_Stats_CardStatsResponse) {
        func date(_ seconds: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }
        self.init(
            note: NoteID(proto.noteID),
            deck: proto.deck,
            homeDeck: proto.hasOriginalDeck ? proto.originalDeck : nil,
            notetype: proto.notetype,
            template: proto.cardType,
            preset: proto.preset,
            added: date(proto.added),
            firstReview: proto.hasFirstReview ? date(proto.firstReview) : nil,
            latestReview: proto.hasLatestReview ? date(proto.latestReview) : nil,
            due: proto.hasDueDate ? date(proto.dueDate) : nil,
            // Also sent for a studied card, as the position it once had.
            position: proto.hasDueDate || !proto.hasDuePosition ? nil : Int(proto.duePosition),
            intervalDays: Int(proto.interval),
            ease: Double(proto.ease) / 10,
            reviews: Int(proto.reviews),
            lapses: Int(proto.lapses),
            averageSeconds: Double(proto.averageSecs),
            totalSeconds: Double(proto.totalSecs),
            usesFSRS: proto.fsrsEnabled,
            memory: proto.fsrsEnabled && proto.hasMemoryState ? Memory(
                stability: Double(proto.memoryState.stability),
                difficulty: Double(proto.memoryState.difficulty)
            ) : nil,
            retrievability: proto.fsrsEnabled && proto.hasFsrsRetrievability ? Double(proto.fsrsRetrievability) : nil,
            desiredRetention: proto.fsrsEnabled && proto.hasDesiredRetention ? Double(proto.desiredRetention) : nil,
            history: proto.revlog.map(Review.init)
        )
    }
}

private extension CardInfo.Review {
    init(_ proto: Anki_Stats_CardStatsResponse.StatsRevlogEntry) {
        self.init(
            date: Date(timeIntervalSince1970: TimeInterval(proto.time)),
            kind: Kind(proto.reviewKind),
            rating: Int16(exactly: proto.buttonChosen).flatMap(Rating.init(rawValue:)),
            interval: Int(proto.interval),
            secondsTaken: Double(proto.takenSecs)
        )
    }
}

private extension CardInfo.Review.Kind {
    init(_ proto: Anki_Stats_RevlogEntry.ReviewKind) {
        self = switch proto {
        case .learning: .learning
        case .review: .review
        case .relearning: .relearning
        case .filtered: .filtered
        case .manual, .UNRECOGNIZED: .manual
        case .rescheduled: .rescheduled
        }
    }
}

extension CardInfo: BridgeDecodable {
    package typealias Proto = Anki_Stats_CardStatsResponse
}
