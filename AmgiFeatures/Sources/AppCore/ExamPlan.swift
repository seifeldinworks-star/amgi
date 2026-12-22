//
//  ExamPlan.swift
//  AppCore
//

public import AnkiKit
public import Foundation

/// The exam the user studies for, and the deck to finish before it.
public struct ExamPlan: Codable, Equatable, Sendable {
    public var name: String
    /// The start of the exam day, wherever the user is.
    public var date: Date {
        get { Self.calendar.date(from: day) ?? .now }
        set { day = Self.calendar.dateComponents([.year, .month, .day], from: newValue) }
    }
    /// Without a time: a moment in Cairo can be another day in Dubai.
    private var day = DateComponents()
    public var deckID: DeckID
    /// The last days before the exam, kept free of new cards.
    public var reviewDays: Int

    public init(name: String, date: Date, deckID: DeckID, reviewDays: Int = 7) {
        self.name = name
        self.deckID = deckID
        self.reviewDays = reviewDays
        self.date = date
    }

    public static let reviewDayChoices = [0, 3, 7, 14, 21, 30]

    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    // MARK: - Saving

    private static func key(_ profileID: String) -> String { "examPlan.\(profileID)" }

    /// Each profile has its own: the deck is one of its collection.
    public static func load(profileID: String = ProfileScope.current(), from defaults: UserDefaults = .standard) -> Self? {
        defaults.data(forKey: key(profileID)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    public static func save(
        _ plan: Self?, profileID: String = ProfileScope.current(), to defaults: UserDefaults = .standard
    ) {
        defaults.set(plan.flatMap { try? JSONEncoder().encode($0) }, forKey: key(profileID))
    }
}

/// What the plan asks for today.
public struct ExamPace: Equatable, Sendable {
    /// Days from today to the exam; negative once it is over.
    public let daysLeft: Int
    /// Days, today included, on which new cards are learned.
    public let learningDays: Int
    /// Cards that were never seen and are not suspended.
    public let newCards: Int
    /// Today's share as it was this morning, so that studying does not lower it.
    private let toLearn: Int

    /// New cards a day to have seen them all in time. Nil when there is no day
    /// left for new cards.
    public var perDay: Int? {
        guard learningDays > 0 else { return nil }
        return (toLearn + learningDays - 1) / learningDays
    }

    /// How many days new cards last at this many a day.
    public func days(at limit: Int) -> Int? {
        limit > 0 ? (toLearn + limit - 1) / limit : nil
    }

    /// - Parameter startedToday: the new cards that were already learned today.
    public init(
        _ plan: ExamPlan, newCards: Int, startedToday: Int = 0, rolloverHour: Int = 4,
        today: Date = .now, calendar: Calendar = .current
    ) {
        let today = AnkiDay.start(of: today, rolloverHour: rolloverHour, calendar: calendar)
        daysLeft = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: plan.date)
        ).day ?? 0
        learningDays = max(0, daysLeft - plan.reviewDays)
        self.newCards = newCards
        toLearn = newCards + startedToday
    }
}
