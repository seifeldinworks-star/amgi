//
//  StudyMomentum.swift
//  ReviewCore
//

/// Something the user did that deserves a moment.
public enum Celebration: Equatable, Sendable {
    /// Right answers in a row.
    case combo(Int)
    /// The first answer of the day: the streak now has this many days.
    case streak(Int)
    /// The answers of the day reached the goal.
    case goal(Int)

    /// Worth the whole screen, not only a note at its top.
    public var isBig: Bool {
        switch self {
        case .combo: false
        case .streak(let days): StudyMomentum.isMilestone(days: days)
        case .goal: true
        }
    }
}

/// Counts what keeps the user going: right answers in a row, the answers of
/// the day and the days in a row.
public struct StudyMomentum: Equatable, Sendable {
    public private(set) var combo = 0
    public private(set) var bestCombo = 0
    /// Answers in this session.
    private var answers = 0
    /// What the collection held when the session began; nil until it is read.
    private var before: (answers: Int, streak: Int)?
    private var previous: (combo: Int, best: Int)?
    private var celebratedGoal = false

    public init() {}

    /// Answers since the day began, in every session and deck.
    public var answersToday: Int? { before.map { $0.answers + answers } }

    /// Days in a row, today included once it has an answer.
    public var streak: Int? {
        before.map { $0.streak + ($0.answers == 0 && answers > 0 ? 1 : 0) }
    }

    /// `streak` counts back from yesterday while today has no answer.
    public mutating func dayRead(answers: Int, streak: Int) {
        before = (answers, streak)
    }

    /// The biggest thing this answer brought about.
    public mutating func answered(correctly isCorrect: Bool, goal: Int) -> Celebration? {
        previous = (combo, bestCombo)
        answers += 1
        combo = isCorrect ? combo + 1 : 0
        bestCombo = max(bestCombo, combo)

        if let answersToday, answersToday == goal, !celebratedGoal {
            celebratedGoal = true
            return .goal(goal)
        }
        if let before, before.answers == 0, answers == 1 { return .streak(before.streak + 1) }
        return Self.isMilestone(combo: combo) ? .combo(combo) : nil
    }

    public mutating func undone() {
        guard let previous else { return }
        (combo, bestCombo) = previous
        self.previous = nil
        answers -= 1
    }

    /// 5, then every ten.
    static func isMilestone(combo: Int) -> Bool { combo == 5 || (combo > 0 && combo.isMultiple(of: 10)) }

    /// The first weeks, then every fifty days and each year.
    public static func isMilestone(days: Int) -> Bool {
        [3, 7, 14, 30].contains(days) || (days > 0 && (days.isMultiple(of: 50) || days.isMultiple(of: 365)))
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.combo == rhs.combo && lhs.bestCombo == rhs.bestCombo && lhs.answersToday == rhs.answersToday
            && lhs.streak == rhs.streak
    }
}
