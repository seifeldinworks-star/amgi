//
//  CardGestureSettingsView.swift
//  SettingsFeature
//

import ReviewFeature
import Sharing
import SwiftUI
import Theme

/// What swiping and tapping on a card does while studying.
struct CardGestureSettingsView: View {
    @Shared(.usesCardGestures) private var isOn
    @Shared(.cardGestureMap) private var map

    var body: some View {
        SettingsPage {
            SettingsGroup {
                SettingsToggleRow(title: L("Swipes and taps"), systemImage: "hand.draw", isOn: Binding($isOn))
            }
            .padding(.top, AmgiSpacing.lg)
            SettingsFootnote(L("Rate a card without the buttons. The buttons stay on the screen."))

            if isOn {
                section(L("Swipes"), CardGesture.swipes)
                SettingsFootnote(L("Before the answer shows, a rating only turns the card over. Swiping up and down works on cards that fit on the screen, so long cards still scroll. A card with a wide table or formula scrolls sideways instead."))
                section(L("Taps"), CardGesture.taps)
                SettingsFootnote(L("Links, buttons, hints and pictures keep their own taps. While “Tap word to look up” is on, so do words."))
            }
        }
        .navigationTitle(L("Swipes and taps"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, _ gestures: [CardGesture]) -> some View {
        Group {
            SettingsSectionHeader(title: title)
            SettingsGroup {
                ForEach(gestures, id: \.self) { gesture in
                    if gesture != gestures.first { SettingsSeparator() }
                    SettingsPickerRow(
                        title: gesture.title, systemImage: gesture.systemImage, selection: action(of: gesture)
                    ) {
                        ForEach(CardGestureAction.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
        }
    }

    private func action(of gesture: CardGesture) -> Binding<CardGestureAction> {
        Binding { map[gesture] } set: { action in $map.withLock { $0[gesture] = action } }
    }
}

private extension CardGesture {
    var systemImage: String {
        switch self {
        case .swipeLeft: "arrow.left"
        case .swipeRight: "arrow.right"
        case .swipeUp: "arrow.up"
        case .swipeDown: "arrow.down"
        case .tapLeft: "rectangle.lefthalf.filled"
        case .tapMiddle: "rectangle.center.inset.filled"
        case .tapRight: "rectangle.righthalf.filled"
        }
    }
}

#if DEBUG

#Preview {
    NavigationStack { CardGestureSettingsView() }
}
#endif
