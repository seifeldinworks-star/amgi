//
//  QuestionLog.swift
//  AnkiKit
//

public import Foundation

/// The question bank questions the user has solved, right or wrong. It lives
/// in the settings of the collection, so it syncs, and no note is changed.
public struct QuestionLog: Codable, Equatable, Sendable {
    public struct Answer: Codable, Equatable, Sendable {
        public var isCorrect: Bool
        public var date: Date
        /// The system of the cards made from the question, or the one the user chose.
        public var system: MedicalSystem?

        public init(isCorrect: Bool, date: Date, system: MedicalSystem?) {
            self.isCorrect = isCorrect
            self.date = date
            self.system = system
        }

        private enum CodingKeys: String, CodingKey {
            case isCorrect = "c", date = "d", system = "s"
        }
    }

    /// By bank, then by question. A question solved again keeps the last answer.
    public private(set) var answers: [String: [String: Answer]] = [:]

    public init() {}

    public mutating func record(_ answer: Answer, bank: QuestionBank, question: String) {
        answers[bank.rawValue, default: [:]][question] = answer
    }

    public mutating func remove(bank: QuestionBank, question: String) {
        answers[bank.rawValue]?[question] = nil
    }

    public func answer(bank: QuestionBank, question: String) -> Answer? {
        answers[bank.rawValue]?[question]
    }

    public struct Score: Equatable, Sendable {
        public var solved = 0
        public var correct = 0

        public init(solved: Int = 0, correct: Int = 0) {
            self.solved = solved
            self.correct = correct
        }

        /// Nil before the first question.
        public var accuracy: Double? { solved > 0 ? Double(correct) / Double(solved) : nil }
    }

    public struct Solved: Equatable, Sendable {
        public let bank: QuestionBank
        public let question: String
        public let answer: Answer
    }

    /// Every solved question, the last one first.
    public var solved: [Solved] {
        QuestionBank.allCases.flatMap { bank in
            (answers[bank.rawValue] ?? [:]).map { Solved(bank: bank, question: $0.key, answer: $0.value) }
        }
        .sorted { ($1.answer.date, $0.question) < ($0.answer.date, $1.question) }
    }
}

extension Sequence<QuestionLog.Solved> {
    public var score: QuestionLog.Score {
        reduce(into: .init()) { score, solved in
            score.solved += 1
            if solved.answer.isCorrect { score.correct += 1 }
        }
    }
}
