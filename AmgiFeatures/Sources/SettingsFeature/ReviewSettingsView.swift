//
//  ReviewSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import SwiftUI
import AppCore
import Theme
import Sharing
import ReviewCore
import ReviewFeature

struct ReviewSettingsView: View {
    @Shared(.openLinksExternally) private var openLinksExternally

    @Shared(.cardContentAlignment) private var cardContentAlignment

    @Shared(.autoMatchCardBackground) private var autoMatchCardBackground

    @Shared(.plainCardsOnAppBackground) private var plainCardsOnAppBackground

    @Shared(.showRemainingDays) private var showRemainingDays

    @Shared(.showNextReviewTime) private var showNextReviewTime

    @Shared(.dailyGoal) private var dailyGoal

    @Shared(.celebrations) private var celebrations

    @Shared(.playAudioInSilentMode) private var playAudioInSilentMode

    @Shared(.usesCardGestures) private var usesCardGestures

    var body: some View {
        SettingsPage {
            motivationSection
            cardDisplaySection
            answerButtonsSection
            gesturesSection
            audioSection
        }
        .navigationTitle(L("Review"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var motivationSection: some View {
        Group {
            SettingsSectionHeader(title: L("Motivation"))
            SettingsGroup {
                SettingsPickerRow(title: L("Daily goal"), systemImage: "star", selection: Binding($dailyGoal)) {
                    ForEach(DailyGoal.choices, id: \.self) { Text("\($0) cards", bundle: .module).tag($0) }
                }
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Celebrations"), systemImage: "party.popper", isOn: Binding($celebrations)
                )
            }
        }
    }

    private var cardDisplaySection: some View {
        Group {
            SettingsSectionHeader(title: L("Card Display"))
            SettingsGroup {
                CardTextSizeSlider()
                    .padding(.horizontal, AmgiSpacing.lg)
                    .padding(.vertical, AmgiSpacing.md)
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Plain cards on the app's background"),
                    systemImage: "rectangle.on.rectangle.slash",
                    isOn: Binding($plainCardsOnAppBackground)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Match toolbar to card background"),
                    systemImage: "paintbrush",
                    isOn: Binding($autoMatchCardBackground)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Open links externally"),
                    systemImage: "arrow.up.right.square",
                    isOn: Binding($openLinksExternally)
                )
                SettingsSeparator()
                SettingsPickerRow(
                    title: L("Content alignment"),
                    systemImage: "arrow.up.and.down.text.horizontal",
                    selection: Binding($cardContentAlignment)
                ) {
                    Text("Center", bundle: .module).tag(CardWebViewContentAlignment.center)
                    Text("Top", bundle: .module).tag(CardWebViewContentAlignment.top)
                }
            }
        }
    }

    private var answerButtonsSection: some View {
        Group {
            SettingsSectionHeader(title: L("Answer Buttons"))
            SettingsGroup {
                SettingsToggleRow(
                    title: L("Show remaining counts"),
                    systemImage: "number",
                    isOn: Binding($showRemainingDays)
                )
                SettingsSeparator()
                SettingsToggleRow(
                    title: L("Show next review time"),
                    systemImage: "clock",
                    isOn: Binding($showNextReviewTime)
                )
            }
        }
    }

    private var gesturesSection: some View {
        SettingsGroup {
            SettingsRowLink(
                title: L("Swipes and taps"),
                systemImage: "hand.draw",
                detail: usesCardGestures ? L("On") : L("Off")
            ) {
                CardGestureSettingsView()
            }
        }
        .padding(.top, AmgiSpacing.lg)
    }

    private var audioSection: some View {
        Group {
            SettingsSectionHeader(title: L("Audio"))
            SettingsGroup {
                SettingsToggleRow(
                    title: L("Play audio in silent mode"),
                    systemImage: "speaker.wave.2",
                    isOn: Binding($playAudioInSilentMode)
                )
            }
        }
    }
}

#if DEBUG

#Preview {
    NavigationStack {
        ReviewSettingsView()
    }
}
#endif
