//
//  ReviewPreferences.swift
//  AppCore
//
//  Created by Vladimir Gusev on 08.08.2026.
//

import AnkiKit
public import Foundation

public enum ReviewPreferences {
    public enum Keys {
        public static let playAudioInSilentMode = "review_pref_play_audio_in_silent_mode"
        public static let showCorrectnessSymbols = "review_pref_show_correctness_symbols"
        public static let showAnswerButtons = "review_pref_show_answer_buttons"
        public static let cardRenderEngine = "review_pref_card_render_engine"
        public static let templateRenderOverrides = "review_pref_template_render_overrides"
        public static let showRemainingDays = "review_pref_show_remaining_days"
        public static let showNextReviewTime = "review_pref_show_next_review_time"
        public static let openLinksExternally = "review_pref_open_links_externally"
        public static let lookupPopupEnabled = "review_pref_lookup_popup_enabled"
        public static let lookupPopupFrontEnabled = "review_pref_lookup_popup_front_enabled"
        public static let lookupPopupBackEnabled = "review_pref_lookup_popup_back_enabled"
        public static let cardContentAlignment = "review_pref_card_content_alignment"
        public static let glassAnswerButtons = "review_pref_glass_answer_buttons"
        public static let autoMatchCardBackground = "review_pref_auto_match_card_background"
    }
}

/// Dictionary lookup. The keys keep their first prefix so saved settings survive.
public enum ReaderPreferences {
    public enum Keys {
        public static let tapLookup = "reader_pref_tap_lookup"
        public static let popupHeight = "reader_pref_popup_height"
        public static let popupFontSize = "reader_pref_popup_font_size"
        public static let popupFrequencyFontSize = "reader_pref_popup_frequency_font_size"
        public static let popupContentFontSize = "reader_pref_popup_content_font_size"
        public static let popupDictionaryNameFontSize = "reader_pref_popup_dictionary_name_font_size"
        public static let popupKanaFontSize = "reader_pref_popup_kana_font_size"
        public static let popupFullWidth = "reader_pref_popup_full_width"
        public static let popupSwipeToDismiss = "reader_pref_popup_swipe_to_dismiss"
        public static let popupCollapseDictionaries = "reader_pref_popup_collapse_dictionaries"
        public static let popupCompactGlossaries = "reader_pref_popup_compact_glossaries"
        public static let popupAudioSourceTemplate = "reader_pref_popup_audio_source_template"
        public static let popupAudioAutoplay = "reader_pref_popup_audio_autoplay"
        public static let popupAudioPlaybackMode = "reader_pref_popup_audio_playback_mode"
        public static let dictionaryMaxResults = "reader_pref_dictionary_max_results"
        public static let dictionaryScanLength = "reader_pref_dictionary_scan_length"
        public static let lookupNoteTemplate = "reader_pref_lookup_note_template"
        public static let popupSearchHistory = "reader_pref_popup_search_history"
        public static let popupCollapsedDictionaries = "reader_pref_popup_collapsed_dictionaries"
    }
}

public enum AppearancePreferences {
    public enum Keys {
        public static let appFont = "appFont"
        public static let showProfileInToolbar = "appearance_show_profile_in_toolbar"
    }
}

public enum CodeEditorPreferences {
    public enum Keys {
        public static let fontSize = "codeEditor_fontSize"
        public static let fontFamily = "codeEditor_fontFamily"
    }

    public static let defaultFontSize: Double = 14
    public static let defaultFontFamily = "Menlo"
}

public enum SyncPreferences {
    public enum Keys {
        static let lastCollectionSyncedAtBase = "sync_pref_collection_last_synced_at"

        public static func lastCollectionSyncedAtForCurrentUser() -> String {
            scoped(lastCollectionSyncedAtBase)
        }

        public static func interruptedForCurrentUser() -> String {
            scoped("sync_pref_interrupted")
        }
    }
}

private extension SyncPreferences.Keys {
    static func scoped(_ base: String) -> String {
        "\(base)__\(SyncPreferences.currentProfileID())"
    }
}

private extension SyncPreferences {
    static func currentProfileID() -> String {
        let selectedUser = ProfileScope.current()
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = selectedUser.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(scalar) : "_"
        }
        let profile = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return profile.isEmpty ? "default" : profile
    }
}
