//
//  SharedKeys.swift
//  AppCore
//
//  Created by Vladimir Gusev on 31.03.2026.
//

import Dependencies
public import Foundation
public import Sharing
public import Theme

// The app's settings, each with its saved name and the value it starts with.
// The saved names must not change, or people lose what they chose.

/// How often the app backs up the cards by itself. The raw value, in hours, is
/// what gets saved.
public enum AutomaticBackupInterval: Int, CaseIterable, Sendable {
    case off = 0
    case hourly = 1
    case sixHourly = 6
    case daily = 24
    case weekly = 168

    /// Days count from midnight. Studying a little earlier than yesterday must
    /// not skip a day.
    public func isDue(last: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard self != .off else { return false }
        guard let last else { return true }
        guard rawValue >= 24 else { return now.timeIntervalSince(last) >= Double(rawValue) * 3600 }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: now)
        ).day ?? 0
        return days >= rawValue / 24
    }
}

/// The goals the onboarding and the settings offer.
public enum DailyGoal {
    public static let choices = [10, 20, 50, 100, 150, 200, 300, 500]
}

/// How long the session on the Study tab can be.
public enum SessionMinutes {
    public static let choices = [10, 20, 30, 45, 60, 90, 120]
}

/// The USMLE exam the statistics list high-yield cards for.
public enum StepExam: String, CaseIterable, Sendable {
    case step1, step2, step3
}

extension SharedReaderKey where Self == AppStorageKey<StepExam>.Default {
    public static var highYieldExam: Self {
        Self[.appStorage("stats_high_yield_exam"), default: .step1]
    }
}

extension SharedReaderKey where Self == AppStorageKey<Bool>.Default {
    public static var onboardingCompleted: Self {
        Self[.appStorage("onboardingCompleted"), default: false]
    }
    public static var showProfileInToolbar: Self {
        Self[.appStorage("appearance_show_profile_in_toolbar"), default: true]
    }
    public static var popupAudioAutoplay: Self {
        Self[.appStorage("reader_pref_popup_audio_autoplay"), default: false]
    }
    public static var popupFullWidth: Self {
        Self[.appStorage("reader_pref_popup_full_width"), default: false]
    }
    public static var popupSwipeToDismiss: Self {
        Self[.appStorage("reader_pref_popup_swipe_to_dismiss"), default: true]
    }
    public static var popupCollapseDictionaries: Self {
        Self[.appStorage("reader_pref_popup_collapse_dictionaries"), default: false]
    }
    public static var popupCompactGlossaries: Self {
        Self[.appStorage("reader_pref_popup_compact_glossaries"), default: false]
    }
    public static var plainCardsOnAppBackground: Self {
        Self[.appStorage("review_pref_plain_cards_on_app_background"), default: true]
    }
    public static var showVoiceBar: Self {
        Self[.appStorage("review_pref_show_voice_bar"), default: false]
    }
    public static var openLinksExternally: Self {
        Self[.appStorage("review_pref_open_links_externally"), default: true]
    }
    public static var autoMatchCardBackground: Self {
        Self[.appStorage("review_pref_auto_match_card_background"), default: true]
    }
    public static var showRemainingDays: Self {
        Self[.appStorage("review_pref_show_remaining_days"), default: true]
    }
    public static var showNextReviewTime: Self {
        Self[.appStorage("review_pref_show_next_review_time"), default: true]
    }
    public static var tapLookup: Self {
        Self[.appStorage("reader_pref_tap_lookup"), default: true]
    }
    /// Combos, streaks and the daily goal get a moment while studying.
    public static var celebrations: Self {
        Self[.appStorage("review_pref_celebrations"), default: true]
    }
    /// One missed day a week does not end a streak.
    public static var streakFreeze: Self {
        Self[.appStorage("review_pref_streak_freeze"), default: true]
    }
    /// A notification on days without studying.
    public static var studyReminder: Self {
        Self[.appStorage("review_pref_study_reminder"), default: false]
    }
    public static var playAudioInSilentMode: Self {
        Self[.appStorage("review_pref_play_audio_in_silent_mode"), default: false]
    }
}

extension SharedReaderKey where Self == AppStorageKey<Double>.Default {
    /// The size of the text on cards, 1 being the size the card asks for.
    public static var cardTextScale: Self {
        Self[.appStorage("review_pref_card_text_scale"), default: 1]
    }
}

extension SharedReaderKey where Self == AppStorageKey<Int>.Default {
    /// How many cards a day the user wants to answer.
    public static var dailyGoal: Self {
        Self[.appStorage("review_pref_daily_goal"), default: 50]
    }
    /// How long the user wants to study a day.
    public static var sessionMinutes: Self {
        Self[.appStorage("study_session_minutes"), default: 20]
    }
    /// When the study reminder comes, in minutes after midnight.
    public static var studyReminderMinute: Self {
        Self[.appStorage("review_pref_study_reminder_minute"), default: 20 * 60]
    }
    public static var dictionaryScanLength: Self {
        Self[.appStorage("reader_pref_dictionary_scan_length"), default: 16]
    }
    public static var dictionaryMaxResults: Self {
        Self[.appStorage("reader_pref_dictionary_max_results"), default: 16]
    }
}

extension SharedReaderKey where Self == AppStorageKey<Double>.Default {
    /// Percent of the screen.
    public static var popupHeight: Self {
        Self[.appStorage("reader_pref_popup_height"), default: 60]
    }
    public static var popupFontSize: Self {
        Self[.appStorage("reader_pref_popup_font_size"), default: 17]
    }
    public static var popupContentFontSize: Self {
        Self[.appStorage("reader_pref_popup_content_font_size"), default: 17]
    }
    public static var popupKanaFontSize: Self {
        Self[.appStorage("reader_pref_popup_kana_font_size"), default: 15]
    }
    public static var popupFrequencyFontSize: Self {
        Self[.appStorage("reader_pref_popup_frequency_font_size"), default: 12]
    }
    public static var popupDictionaryNameFontSize: Self {
        Self[.appStorage("reader_pref_popup_dictionary_name_font_size"), default: 11]
    }
    public static var codeEditorFontSize: Self {
        Self[.appStorage("codeEditor_fontSize"), default: 14]
    }
}

extension SharedReaderKey where Self == AppStorageKey<String>.Default {
    public static var lookupNoteTemplate: Self {
        Self[.appStorage("reader_pref_lookup_note_template"), default: ""]
    }
    public static var popupAudioSourceTemplate: Self {
        Self[.appStorage("reader_pref_popup_audio_source_template"), default: ""]
    }
    public static var popupSearchHistory: Self {
        Self[.appStorage("reader_pref_popup_search_history"), default: "[]"]
    }
    public static var popupCollapsedDictionaries: Self {
        Self[.appStorage("reader_pref_popup_collapsed_dictionaries"), default: "[]"]
    }
    public static var templateRenderOverrides: Self {
        Self[.appStorage("review_pref_template_render_overrides"), default: "{}"]
    }
    public static var codeEditorFontFamily: Self {
        Self[.appStorage("codeEditor_fontFamily"), default: "Menlo"]
    }
}

extension SharedReaderKey where Self == AppStorageKey<AutomaticBackupInterval>.Default {
    public static var automaticBackups: Self {
        Self[.appStorage("backup_automatic_hours"), default: .daily]
    }
}

extension SharedReaderKey where Self == AppStorageKey<AppFont>.Default {
    public static var appFont: Self {
        // Reading a setting saves its default, so everyone who opened an older
        // version has "system" under "appFont" whether they chose it or not.
        // Only a serif saved there was a choice.
        @Dependency(\.defaultAppStorage) var saved
        let font: AppFont = saved.string(forKey: "appFont") == AppFont.serif.rawValue ? .serif : .rounded
        return Self[.appStorage("app_font"), default: font]
    }
}
