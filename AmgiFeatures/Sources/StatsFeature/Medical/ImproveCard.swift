//
//  ImproveCard.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import StatsCharts
import SwiftUI
import Theme
import UI

/// The first things to work on, on the way to the rest of them: the weakest
/// systems as rings, and below them the weakest topic and the fading cards.
struct ImproveCard: View {
    /// Nil until the cards are sorted.
    let report: StudyReport?
    let onOpen: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: onOpen) {
            AmgiCard(cornerRadius: AmgiRadius.inset) {
                VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                    HStack(spacing: AmgiSpacing.sm) {
                        AmgiIconView(.target)
                        Text("What to Improve", bundle: .module)
                            .amgiFont(.bodyEmphasis)
                            .foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 0)
                        if report == nil { ProgressView() } else { Chevron() }
                    }
                    if let report { summary(report) }
                }
            }
        }
        .buttonStyle(.pressScale)
        .accessibilityHint(L("Opens the medical systems"))
    }

    private var isLarge: Bool { typeSize.isAccessibilitySize }

    @ViewBuilder
    private func summary(_ report: StudyReport) -> some View {
        let systems = report.weakestSystems.prefix(3)
        let topic = report.weakestTopics(limit: 1).first
        let fading = report.fading(name: "").tally.cards
        if !systems.isEmpty || topic != nil {
            Text("What you remember least. The goal is \(Palette.cardSteps.good.formatted(.percent.precision(.fractionLength(0)))).", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        if !systems.isEmpty {
            let layout = isLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: AmgiSpacing.md))
                : AnyLayout(HStackLayout(alignment: .top, spacing: AmgiSpacing.sm))
            layout {
                ForEach(systems, id: \.system) { system, group in
                    SystemMedal(system: system, share: group.tally.retention ?? 0)
                }
            }
        }
        if topic != nil || fading > 0 {
            let layout = isLarge
                ? AnyLayout(VStackLayout(spacing: AmgiSpacing.sm)) : AnyLayout(HStackLayout(spacing: AmgiSpacing.sm))
            layout {
                if let topic {
                    StatTile(
                        (topic.tally.retention ?? 0).formatted(.percent.precision(.fractionLength(0))), topic.name,
                        icon: topic.icon(place: nil), color: topic.color(in: palette, place: nil)
                    )
                }
                if fading > 0 {
                    StatTile(fading.formatted(), L("Fading Cards"), icon: .curve, color: palette.fill(.warning))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        if systems.isEmpty, topic == nil, fading == 0 {
            Text("Cards and questions by system", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }
}

/// A number and what it counts, on the colour of its icon.
struct StatTile: View {
    private let number: String
    private let title: String
    private let icon: AmgiIcon
    private let color: Color

    @Environment(\.palette) private var palette

    init(_ number: String, _ title: String, icon: AmgiIcon, color: Color) {
        self.number = number
        self.title = title
        self.icon = icon
        self.color = color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack {
                Text(number).amgiFont(.cardTitle, .monospacedDigits)
                Spacer(minLength: 0)
                AmgiIconView(icon, size: 30).dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            Text(title).amgiFont(.caption).multilineTextAlignment(.leading)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A system's picture in a ring of how much of it is remembered.
private struct SystemMedal: View {
    let system: MedicalSystem
    let share: Double

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(HStackLayout(spacing: AmgiSpacing.md)) : AnyLayout(VStackLayout(spacing: AmgiSpacing.xs))
        layout {
            ProgressRing(fraction: share, color: system.color(in: palette), lineWidth: 8, mark: Palette.cardSteps.good) {
                AmgiIconView(system.icon, size: 38).dynamicTypeSize(.large)
            }
            .frame(width: 80, height: 80)
            VStack(alignment: isLarge ? .leading : .center, spacing: 0) {
                Text(share, format: .percent.precision(.fractionLength(0)))
                    .amgiFont(.bodyEmphasis, .monospacedDigits)
                    .foregroundStyle(palette.textPrimary)
                Text(system.title)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(isLarge ? .leading : .center)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .center)
        .accessibilityElement(children: .combine)
    }
}
