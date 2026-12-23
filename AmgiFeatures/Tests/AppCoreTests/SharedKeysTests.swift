//
//  SharedKeysTests.swift
//  AppCoreTests
//

import Dependencies
import Foundation
import Sharing
import Testing
import Theme
@testable import AppCore

struct SharedKeysTests {
    /// These names are already saved on people's phones. With another name the
    /// setting would go back to its default.
    @Test func settingsKeepTheirSavedNames() throws {
        let suite = "settings-" + UUID().uuidString
        let saved = try #require(UserDefaults(suiteName: suite))
        defer { saved.removePersistentDomain(forName: suite) }
        let values: [String: Any] = [
            "appearance_show_profile_in_toolbar": false,
            "reader_pref_tap_lookup": false,
            "review_pref_play_audio_in_silent_mode": true,
            "reader_pref_dictionary_scan_length": 9,
            "reader_pref_popup_height": 45.0,
            "codeEditor_fontFamily": "Courier",
            "review_pref_template_render_overrides": "{\"1:0\":\"html\"}",
            "appFont": "serif",
            "backup_automatic_hours": 168,
        ]
        saved.setValuesForKeys(values)
        withDependencies {
            $0.defaultAppStorage = saved
        } operation: {
            @Shared(.showProfileInToolbar) var showProfile
            @Shared(.tapLookup) var tapLookup
            @Shared(.playAudioInSilentMode) var silentMode
            @Shared(.dictionaryScanLength) var scanLength
            @Shared(.popupHeight) var popupHeight
            @Shared(.codeEditorFontFamily) var fontFamily
            @Shared(.templateRenderOverrides) var overrides
            @Shared(.appFont) var appFont
            @Shared(.automaticBackups) var automaticBackups
            #expect(!showProfile)
            #expect(!tapLookup)
            #expect(silentMode)
            #expect(scanLength == 9)
            #expect(popupHeight == 45)
            #expect(fontFamily == "Courier")
            #expect(overrides == "{\"1:0\":\"html\"}")
            #expect(appFont == .serif)
            #expect(automaticBackups == .weekly)
        }
    }

    /// Older versions saved "system" for everyone, chosen or not.
    @Test func theOldDefaultFontGivesWayToTheNewOne() throws {
        let suite = "settings-" + UUID().uuidString
        let saved = try #require(UserDefaults(suiteName: suite))
        defer { saved.removePersistentDomain(forName: suite) }
        saved.set("system", forKey: "appFont")
        withDependencies {
            $0.defaultAppStorage = saved
        } operation: {
            @Shared(.appFont) var appFont
            #expect(appFont == .rounded)
        }
    }
}
