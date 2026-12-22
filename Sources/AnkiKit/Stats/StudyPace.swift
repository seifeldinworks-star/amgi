//
//  StudyPace.swift
//  AnkiKit
//

/// How long the user's cards take, from their own answer times.
public struct StudyPace: Equatable, Sendable {
    /// Seconds for one card today, with every answer it needs.
    let new: Double
    let learning: Double
    let review: Double

    /// Fewer answers say too little about the next ones.
    static let answersNeeded = 20
    /// Learning steps show a new card about twice before it is done for the day.
    private static let answersPerNewCard = 2.0

    /// Nil without enough answers in the last `days` days.
    public init?(_ reviews: ReviewCountsAndTimes, days: Int = 90) {
        func sum(_ series: [Int: ReviewCountsAndTimes.Reviews]) -> ReviewCountsAndTimes.Reviews {
            series.lazy.filter { $0.key > -days && $0.key <= 0 }.map(\.value).reduce(into: .init()) {
                $0.learn += $1.learn
                $0.relearn += $1.relearn
                $0.young += $1.young
                $0.mature += $1.mature
                $0.filtered += $1.filtered
            }
        }
        let count = sum(reviews.count), millis = sum(reviews.time)
        guard count.total >= Self.answersNeeded, millis.total > 0 else { return nil }
        let usual = Double(millis.total) / Double(count.total) / 1000
        func seconds(_ millis: Int, _ count: Int) -> Double {
            count >= Self.answersNeeded / 2 ? Double(millis) / Double(count) / 1000 : usual
        }
        learning = seconds(millis.learn, count.learn)
        new = learning * Self.answersPerNewCard
        let reviewed = count.young + count.mature
        // A forgotten card is asked again the same day.
        let again = reviewed >= Self.answersNeeded / 2 ? Double(millis.relearn) / Double(reviewed) / 1000 : 0
        review = seconds(millis.young + millis.mature, reviewed) + again
    }

    /// Whole minutes for these cards; at least one when there are any.
    public func minutes(for counts: DeckCounts) -> Int {
        guard counts.total > 0 else { return 0 }
        let seconds = Double(counts.newCount) * new + Double(counts.learnCount) * learning
            + Double(counts.reviewCount) * review
        return max(1, Int((seconds / 60).rounded()))
    }
}
