//
//  RatingBar.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 20.07.2026.
//

import SwiftUI
import Theme
import AnkiKit

/// The four answer buttons, each in its own colour, with the next interval
/// above the label.
struct RatingBar: View {
    let intervals: [Rating: String]
    let showIntervals: Bool
    let isDisabled: Bool
    let shortcutsEnabled: Bool
    let onRate: (Rating) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct Choice {
        let rating: Rating
        let label: String
        let key: Character
    }

    private var choices: [Choice] {
        [
            Choice(rating: .again, label: L("Again"), key: "1"),
            Choice(rating: .hard, label: L("Hard"), key: "2"),
            Choice(rating: .good, label: L("Good"), key: "3"),
            Choice(rating: .easy, label: L("Easy"), key: "4"),
        ]
    }

    private func color(for rating: Rating) -> Color {
        switch rating {
        case .again: palette.fill(.danger)
        case .hard: palette.fill(.warning)
        case .good: palette.fill(.positive)
        case .easy: palette.fill(.info)
        }
    }

    var body: some View {
        layout
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
    }

    @ViewBuilder
    private var layout: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    ratingCard(choices[0])
                    ratingCard(choices[1])
                }
                GridRow {
                    ratingCard(choices[2])
                    ratingCard(choices[3])
                }
            }
        } else {
            HStack(spacing: 10) {
                ForEach(choices, id: \.rating) { ratingCard($0) }
            }
        }
    }

    private func ratingCard(_ choice: Choice) -> some View {
        ratingCard(choice.rating, label: choice.label, color: color(for: choice.rating))
            .keyboardShortcut(
                shortcutsEnabled
                    ? KeyboardShortcut(KeyEquivalent(choice.key), modifiers: [])
                    : nil
            )
    }

    private func ratingCard(_ rating: Rating, label: String, color: Color) -> some View {
        Button {
            onRate(rating)
        } label: {
            VStack(spacing: 4) {
                if showIntervals {
                    Text(intervals[rating] ?? " ")
                        .amgiFont(.captionBold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Text(label)
                    .amgiFont(.bodyEmphasis)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        .buttonStyle(AmgiFilledButtonStyle(color))
        .disabled(isDisabled)
        .accessibilityLabel("\(label)\(showIntervals ? L(", next in \(intervals[rating] ?? "")") : "")")
    }
}

#if DEBUG
#Preview("Rating bar") {
    RatingBar(
        intervals: [.again: "<1m", .hard: "8m", .good: "10m", .easy: "4d"],
        showIntervals: true,
        isDisabled: false,
        shortcutsEnabled: true,
        onRate: { _ in }
    )
}

#Preview("Rating bar · accessibility size") {
    RatingBar(
        intervals: [.again: "<1m", .hard: "8m", .good: "10m", .easy: "4d"],
        showIntervals: true,
        isDisabled: false,
        shortcutsEnabled: true,
        onRate: { _ in }
    )
    .dynamicTypeSize(.accessibility3)
}
#endif
