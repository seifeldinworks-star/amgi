//
//  LookupPopupSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 05.05.2026.
//

import Sharing
import SwiftUI
import Theme
import AppCore

/// How the dictionary popup opens during review, and how it looks.
struct LookupPopupSettingsView: View {
    @Shared(.appStorage(ReaderPreferences.Keys.tapLookup))
    private var tapLookup: Bool = true

    @Shared(.appStorage(ReaderPreferences.Keys.popupHeight))
    private var popupHeight: Double = 60
    @Shared(.appStorage(ReaderPreferences.Keys.popupFullWidth))
    private var popupFullWidth: Bool = false
    @Shared(.appStorage(ReaderPreferences.Keys.popupSwipeToDismiss))
    private var popupSwipeToDismiss: Bool = true
    @Shared(.appStorage(ReaderPreferences.Keys.popupCollapseDictionaries))
    private var popupCollapseDictionaries: Bool = false
    @Shared(.appStorage(ReaderPreferences.Keys.popupCompactGlossaries))
    private var popupCompactGlossaries: Bool = false
    @Shared(.appStorage(ReaderPreferences.Keys.popupFontSize))
    private var popupFontSize: Double = 17
    @Shared(.appStorage(ReaderPreferences.Keys.popupContentFontSize))
    private var popupContentFontSize: Double = 17
    @Shared(.appStorage(ReaderPreferences.Keys.popupKanaFontSize))
    private var popupKanaFontSize: Double = 15
    @Shared(.appStorage(ReaderPreferences.Keys.popupFrequencyFontSize))
    private var popupFrequencyFontSize: Double = 12
    @Shared(.appStorage(ReaderPreferences.Keys.popupDictionaryNameFontSize))
    private var popupDictionaryNameFontSize: Double = 11

    var body: some View {
        SettingsPage {
            popupSection
        }
        .navigationTitle(L("Lookup Popup"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var popupSection: some View {
        Group {
            SettingsGroup {
                SettingsToggleRow(
                    title: L("Tap word to look up"),
                    systemImage: "hand.tap",
                    tone: .info,
                    isOn: Binding($tapLookup)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Full-screen popup"),
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    tone: .accent,
                    isOn: Binding($popupFullWidth)
                )
                if !popupFullWidth {
                    SettingsSeparator()
                    SettingsStepperRow(
                        title: L("Popup height"),
                        systemImage: "arrow.up.and.down",
                        tone: .accent,
                        value: Binding($popupHeight),
                        range: 30...95,
                        step: 5
                    ) { "\(Int($0))%" }
                }
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Swipe-down handle"),
                    systemImage: "hand.draw",
                    tone: .info,
                    isOn: Binding($popupSwipeToDismiss)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Collapse dictionaries"),
                    systemImage: "rectangle.compress.vertical",
                    tone: .neutral,
                    isOn: Binding($popupCollapseDictionaries)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Compact glossaries"),
                    systemImage: "list.bullet",
                    tone: .neutral,
                    isOn: Binding($popupCompactGlossaries)
                )
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Body font"),
                    systemImage: "textformat.size",
                    tone: .mature,
                    value: Binding($popupFontSize),
                    range: 11...28,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Definition font"),
                    systemImage: "text.alignleft",
                    tone: .mature,
                    value: Binding($popupContentFontSize),
                    range: 11...28,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Reading font"),
                    systemImage: "quote.bubble",
                    tone: .link,
                    value: Binding($popupKanaFontSize),
                    range: 9...24,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Frequency font"),
                    systemImage: "number",
                    tone: .review,
                    value: Binding($popupFrequencyFontSize),
                    range: 8...20,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Dictionary header"),
                    systemImage: "character.book.closed",
                    tone: .learning,
                    value: Binding($popupDictionaryNameFontSize),
                    range: 8...20,
                    step: 1
                ) { "\(Int($0))pt" }
            }
        }
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { LookupPopupSettingsView() }
}
#endif
