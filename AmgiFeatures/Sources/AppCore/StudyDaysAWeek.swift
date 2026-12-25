//
//  StudyDaysAWeek.swift
//  AppCore
//

public import AnkiKit
public import Foundation

/// On how many days a week the user means to study a deck. What they did before
/// says little about it, so they choose.
public enum StudyDaysAWeek {
    private static func key(_ profileID: String) -> String { "studyDaysAWeek.\(profileID)" }

    /// Each profile has its own decks. Nil until the user chose.
    public static func load(
        _ deck: DeckID, profileID: String = ProfileScope.current(), from defaults: UserDefaults = .standard
    ) -> Int? {
        defaults.dictionary(forKey: key(profileID))?[String(deck.rawValue)] as? Int
    }

    public static func save(
        _ days: Int, for deck: DeckID, profileID: String = ProfileScope.current(), to defaults: UserDefaults = .standard
    ) {
        var all = defaults.dictionary(forKey: key(profileID)) ?? [:]
        all[String(deck.rawValue)] = days
        defaults.set(all, forKey: key(profileID))
    }
}
