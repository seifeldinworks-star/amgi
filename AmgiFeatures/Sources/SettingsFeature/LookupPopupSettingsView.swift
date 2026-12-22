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
    @Shared(.tapLookup) private var tapLookup

    @Shared(.popupHeight) private var popupHeight
    @Shared(.popupFullWidth) private var popupFullWidth
    @Shared(.popupSwipeToDismiss) private var popupSwipeToDismiss
    @Shared(.popupCollapseDictionaries) private var popupCollapseDictionaries
    @Shared(.popupCompactGlossaries) private var popupCompactGlossaries
    @Shared(.popupFontSize) private var popupFontSize
    @Shared(.popupContentFontSize) private var popupContentFontSize
    @Shared(.popupKanaFontSize) private var popupKanaFontSize
    @Shared(.popupFrequencyFontSize) private var popupFrequencyFontSize
    @Shared(.popupDictionaryNameFontSize) private var popupDictionaryNameFontSize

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
                    isOn: Binding($tapLookup)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Full-screen popup"),
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    isOn: Binding($popupFullWidth)
                )
                if !popupFullWidth {
                    SettingsSeparator()
                    SettingsStepperRow(
                        title: L("Popup height"),
                        systemImage: "arrow.up.and.down",
                        value: Binding($popupHeight),
                        range: 30...95,
                        step: 5
                    ) { "\(Int($0))%" }
                }
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Swipe-down handle"),
                    systemImage: "hand.draw",
                    isOn: Binding($popupSwipeToDismiss)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Collapse dictionaries"),
                    systemImage: "rectangle.compress.vertical",
                    isOn: Binding($popupCollapseDictionaries)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Compact glossaries"),
                    systemImage: "list.bullet",
                    isOn: Binding($popupCompactGlossaries)
                )
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Body font"),
                    systemImage: "textformat.size",
                    value: Binding($popupFontSize),
                    range: 11...28,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Definition font"),
                    systemImage: "text.alignleft",
                    value: Binding($popupContentFontSize),
                    range: 11...28,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Reading font"),
                    systemImage: "quote.bubble",
                    value: Binding($popupKanaFontSize),
                    range: 9...24,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Frequency font"),
                    systemImage: "number",
                    value: Binding($popupFrequencyFontSize),
                    range: 8...20,
                    step: 1
                ) { "\(Int($0))pt" }
                SettingsSeparator()
                SettingsStepperRow(
                    title: L("Dictionary header"),
                    systemImage: "character.book.closed",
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
