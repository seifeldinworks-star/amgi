//
//  ReviewFinishedView.swift
//  ReviewFeature
//

import AnkiKit
import AppCore
import ReviewCore
import Sharing
import SwiftUI
import Theme
import UI

/// The end of a session: what was done, the day's goal and the streak, each
/// arriving after the other.
struct ReviewFinishedView: View {
    let session: ReviewSession
    let onDone: () -> Void

    @Shared(.dailyGoal) private var dailyGoal
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 96
    /// How many of the parts have arrived.
    @State private var arrived = 0

    private var stats: SessionStats { session.sessionStats }
    /// Three right answers are luck, ten are not.
    private var isPerfect: Bool { stats.reviewed >= 10 && stats.correct == stats.reviewed }

    var body: some View {
        ScrollView {
            VStack(spacing: AmgiSpacing.lg) {
                glyph
                Text(isPerfect ? L("Perfect!") : L("Congratulations!"))
                    .amgiFont(.displayHero)
                    .foregroundStyle(palette.textPrimary)
                Text("You've reviewed \(stats.reviewed) cards", bundle: .module)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textSecondary)
                if stats.reviewed > 0 {
                    tiles
                    if let today = session.momentum.answersToday, let streak = session.momentum.streak {
                        dayCard(today: today, streak: streak).arriving(arrived > 4)
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
        .safeAreaInset(edge: .bottom) {
            Button(action: onDone) {
                Text("Done", bundle: .module).frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiPrimaryButtonStyle())
            .controlSize(.large)
            .padding()
            .reviewStudyNotice(session.studyNotice)
        }
        .background {
            if stats.reviewed > 0 { Confetti(colors: palette.deckColors) }
        }
        .task {
            for part in 1...5 {
                try? await Task.sleep(for: .milliseconds(part == 1 ? 50 : 160))
                withAnimation(AmgiMotion.momentum) { arrived = part }
            }
        }
        .sensoryFeedback(trigger: arrived) { _, part in
            stats.reviewed > 0 && part > 1 ? .impact(weight: .light) : nil
        }
    }

    private var glyph: some View {
        Image(systemName: isPerfect ? "crown.fill" : stats.reviewed > 0 ? "trophy.fill" : "checkmark.circle.fill")
            .font(.system(size: glyphSize))
            .foregroundStyle(stats.reviewed > 0 ? palette.fill(.warning) : palette.fill(.positive))
            .symbolEffect(.bounce, value: arrived > 0)
            .arriving(arrived > 0)
            .accessibilityHidden(true)   // the title below says it
    }

    private var tiles: some View {
        HStack(spacing: AmgiSpacing.md) {
            tile(L("Cards"), stats.reviewed.formatted(), palette.fill(.info)).arriving(arrived > 1)
            tile(L("Accuracy"), stats.accuracy.formatted(.percent.precision(.fractionLength(0))), palette.fill(.positive))
                .arriving(arrived > 2)
            if session.momentum.bestCombo >= 5 {
                tile(L("Best run"), session.momentum.bestCombo.formatted(), palette.comboColor(session.momentum.bestCombo))
                    .arriving(arrived > 3)
            } else {
                tile(
                    L("Time"), Duration.milliseconds(stats.totalTimeMs).formatted(.time(pattern: .minuteSecond)),
                    palette.fill(.mature)
                )
                .arriving(arrived > 3)
            }
        }
    }

    private func tile(_ label: String, _ value: String, _ color: Color) -> some View {
        AmgiCard(
            background: .filled(color),
            contentInsets: EdgeInsets(
                top: AmgiSpacing.md, leading: AmgiSpacing.xs, bottom: AmgiSpacing.md, trailing: AmgiSpacing.xs
            )
        ) {
            VStack(spacing: AmgiSpacing.xxs) {
                Text(value).amgiFont(.cardTitle, .monospacedDigits)
                Text(label).amgiFont(.captionBold)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(palette.label(on: color))
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
    }

    private func dayCard(today: Int, streak: Int) -> some View {
        AmgiCard(cornerRadius: AmgiRadius.inset) {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                Label {
                    Text("\(streak) day streak!", bundle: .module).foregroundStyle(palette.textPrimary)
                } icon: {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(palette.fill(.warning))
                        .symbolEffect(.bounce, value: arrived > 4)
                }
                .amgiFont(.cardTitle)
                VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                    ThickProgressBar(
                        fraction: arrived > 4 ? Double(today) / Double(max(dailyGoal, 1)) : 0,
                        fill: palette.fill(today >= dailyGoal ? .positive : .warning)
                    )
                    Text("\(today) of \(dailyGoal) cards today", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    /// Pops in where it belongs; under Reduce Motion it only fades.
    func arriving(_ hasArrived: Bool) -> some View {
        opacity(hasArrived ? 1 : 0)
            .scaleEffect(hasArrived || AmgiMotion.prefersReducedMotion ? 1 : 0.6)
    }
}
