//
//  RwkvCard.swift
//  AnkiKit
//

/// How the chance to know a card falls after an answer.
public struct ForgettingCurve: Equatable, Hashable, Sendable {
    /// Days until the chance has fallen to 90%.
    public let lasts: Double
    /// The chance over `span` days, each at its `day`.
    public let span: Double
    public let recall: [Double]

    public init(lasts: Double, span: Double, recall: [Double]) {
        self.lasts = lasts
        self.span = span
        self.recall = recall
    }

    public var points: [(day: Double, recall: Double)] {
        recall.enumerated().map { (Self.day($0, of: recall.count - 1, span: span), $1) }
    }

    /// The steps widen with the days, as a card is forgotten fastest right after
    /// the answer. The engine takes the same.
    public static func day(_ step: Int, of steps: Int, span: Double) -> Double {
        let share = Double(step) / Double(max(1, steps))
        return span * share * share
    }
}

/// What RWKV knows about one card.
public struct RwkvCard: Equatable, Sendable {
    public enum Engine: String, Equatable, Sendable, Decodable {
        case fsrs, rwkv
    }

    /// The chance to know it now. Nil while FSRS is the one to say it.
    public let recall: Double?
    /// As expected right after the latest answer. Nil while FSRS sets the dates.
    public let curve: ForgettingCurve?
    /// Days since that answer.
    public let since: Double?
    /// Who set the date it has now. Nil if no answer did.
    public let dateBy: Engine?

    public init(recall: Double?, curve: ForgettingCurve?, since: Double?, dateBy: Engine?) {
        self.recall = recall
        self.curve = curve
        self.since = since
        self.dateBy = dateBy
    }
}
