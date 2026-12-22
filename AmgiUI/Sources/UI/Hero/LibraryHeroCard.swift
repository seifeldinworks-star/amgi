//
//  LibraryHeroCard.swift
//  UI
//
//  Created by Vladimir Gusev on 14.05.2026.
//

public import SwiftUI
import Theme

/// The Library's lead card: what is due, the streak, the last 14 days, and the
/// screen's one main button.
///
/// `data.totalDue == 0` disables the CTA; the rest still renders so
/// the user sees their streak + sparkline.
public struct LibraryHeroCard: View {
    let data: HeroData
    let onStartReview: () -> Void
    /// True while the review-history fetch that feeds `streak` and
    /// `last14Days` is still in flight. `totalDue` and `deckCount` come from
    /// the deck tree and are real immediately, so the card renders at once and
    /// only the history-derived decorations are shown as placeholders — a
    /// confident "0 day streak" that flips to 36 a second later is a worse
    /// answer than an obvious placeholder.
    let activityPending: Bool

    @Environment(\.palette) private var palette

    public init(
        data: HeroData,
        activityPending: Bool = false,
        onStartReview: @escaping () -> Void
    ) {
        self.data = data
        self.activityPending = activityPending
        self.onStartReview = onStartReview
    }

    public var body: some View {
        AmgiCard(background: palette.banner.map(AmgiCardBackground.filled) ?? .surface) {
            LibraryHeroContent(
                data: data,
                activityPending: activityPending,
                onStartReview: onStartReview,
                pagePalette: palette
            )
        }
    }
}

extension EnvironmentValues {
    /// How many cards a day the user wants to answer; nil shows no goal.
    @Entry public var dailyGoal: Int?
}

private struct LibraryHeroContent: View {
    let data: HeroData
    let activityPending: Bool
    let onStartReview: () -> Void
    /// The palette outside this card, for the pill that sits on it.
    let pagePalette: Palette

    @Environment(\.palette) private var palette
    @Environment(\.dailyGoal) private var dailyGoal

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Due today", bundle: .module)
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textSecondary)
                    Text(data.totalDue, format: .number)
                        .amgiFont(size: 56, weight: .bold, tracking: -1.2, relativeTo: .largeTitle)
                        .foregroundStyle(palette.textPrimary)
                        .contentTransition(.numericText())
                        .animation(AmgiMotion.standard, value: data.totalDue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("cards across \(data.deckCount) decks", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                    if let minutes = data.minutes, data.totalDue > 0 {
                        StudyTimeLabel(minutes: minutes)
                            .padding(.top, AmgiSpacing.xs)
                    }
                }
                Spacer(minLength: AmgiSpacing.md)
                StreakBadge(days: data.streak)
                    .environment(\.palette, pagePalette)
                    .redacted(reason: activityPending ? .placeholder : [])
            }

            SparklineBars(values: data.last14Days)
                .frame(height: 28)
                .redacted(reason: activityPending ? .placeholder : [])

            if let dailyGoal {
                GoalRow(done: data.last14Days.last ?? 0, goal: dailyGoal)
                    .redacted(reason: activityPending ? .placeholder : [])
            }

            StudyButton(
                title: L("Start today's review"),
                isDisabled: data.totalDue == 0,
                onTap: onStartReview
            )
        }
    }
}

// MARK: - Streak

private struct StreakBadge: View {
    let days: Int

    @Environment(\.palette) private var palette

    var body: some View {
        if days > 0 {
            HStack(spacing: AmgiSpacing.xs) {
                AmgiIconView(.flame, size: 20, relativeTo: .footnote)
                Text(days, format: .number)
                    .amgiFont(size: 14, weight: .semibold, relativeTo: .footnote)
                    .monospacedDigit()
            }
            .foregroundStyle(palette.warning)
            .padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.xs + 2)
            .background(palette.surface, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Streak: \(days)", bundle: .module))
        }
    }
}

// MARK: - Daily goal

private struct GoalRow: View {
    let done: Int
    let goal: Int

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            AmgiIconView(.star, size: 22, relativeTo: .footnote)
                .saturation(done >= goal ? 1 : 0)
                .scaleEffect(done >= goal ? 1.15 : 1)
                .animation(AmgiMotion.momentum, value: done >= goal)
            ThickProgressBar(fraction: Double(done) / Double(max(goal, 1)), fill: palette.accent)
            Text("\(done)/\(goal)").monospacedDigit()
        }
        .amgiFont(.captionBold)
        .foregroundStyle(palette.textPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Daily goal", bundle: .module))
        .accessibilityValue(Text("\(done) of \(goal) cards", bundle: .module))
    }
}

// MARK: - 14-day sparkline

private struct SparklineBars: View {
    let values: [Int]

    @Environment(\.palette) private var palette

    var body: some View {
        let maxValue = max(values.max() ?? 0, 1)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: AmgiSpacing.xs) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    // A zero day is a faint baseline tick, not a short bar —
                    // the 4pt floor otherwise renders 0 and 1 identically, and
                    // an all-zero series as 14 stubs that read as real data.
                    // Today is the last bar, in full colour.
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(value == 0
                              ? palette.separator
                              : palette.accent.opacity(index == values.count - 1 ? 1 : 0.35))
                        .frame(height: value == 0
                               ? 2
                               : max(4, geo.size.height * CGFloat(value) / CGFloat(maxValue)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Populated") {
    LibraryHeroCard(
        data: HeroData(
            totalDue: 680,
            deckCount: 7,
            streak: 36,
            last14Days: [3, 5, 2, 7, 6, 9, 4, 8, 6, 5, 7, 3, 8, 5]
        ),
        onStartReview: {}
    )
    .padding(16)
    .background(Color.gray.opacity(0.12))
    .environment(\.palette, .vividLight)
}

#Preview("Zero due — CTA disabled") {
    LibraryHeroCard(
        data: HeroData(
            totalDue: 0,
            deckCount: 4,
            streak: 12,
            last14Days: [3, 5, 0, 0, 6, 9, 4, 8, 6, 0, 7, 3, 8, 0]
        ),
        onStartReview: {}
    )
    .padding(16)
    .background(Color.gray.opacity(0.12))
    .environment(\.palette, .vividLight)
}

#Preview("Streak zero — badge hidden") {
    LibraryHeroCard(
        data: HeroData(
            totalDue: 42,
            deckCount: 3,
            streak: 0,
            last14Days: Array(repeating: 0, count: 14)
        ),
        onStartReview: {}
    )
    .padding(16)
    .background(Color.gray.opacity(0.12))
    .environment(\.palette, .vividLight)
}
#endif
