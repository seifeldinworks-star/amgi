//
//  WeakTopics.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import StatsCharts
import SwiftUI
import Theme
import UI

/// The systems the user forgets most, as bars like those of the topics.
struct WeakSystems: View {
    let systems: [(system: MedicalSystem, group: StudyGroup)]
    let report: StudyReport
    let model: MedicalStatsModel

    private static var source: [String] {
        [
            L("This comes from your own answers. It counts how often you still knew a card when it came back at least a day later."),
            L("A system is listed from \(StudyTally.testsToJudge) answers on, if you remembered less than \(StudyTally.goodRetention.formatted(.percent))."),
        ]
    }

    @Environment(\.palette) private var palette

    var body: some View {
        if !systems.isEmpty {
            StatsSection(L("Weakest Systems"), source: Self.source) {
                ForEach(systems, id: \.system) { system, group in
                    if system != systems.first?.system { RowLine() }
                    NavigationLink {
                        StudyGroupView(group: group, system: system, report: report, model: model)
                    } label: {
                        RememberedBar(
                            name: system.title, icon: system.icon, share: group.tally.retention ?? 0,
                            color: system.color(in: palette)
                        )
                        .spoken(system.title, group.tally)
                    }
                    .buttonStyle(.pressScale)
                }
                GoalLegend()
            }
        }
    }
}

/// The topics the user forgets most: the clearest one large, as the place to
/// start, and the others as bars, the shortest first.
struct WeakTopics: View {
    let topics: [StudyGroup]
    let report: StudyReport
    let model: MedicalStatsModel
    /// The system whose page the topics are on. Its picture is not repeated.
    var place: MedicalSystem?

    private static var source: [String] {
        [
            L("This comes from your own answers. It counts how often you still knew a card when it came back at least a day later."),
            L("A topic is listed from \(StudyTally.testsToJudgeTopic) answers on, if you remembered less than \(StudyTally.goodRetention.formatted(.percent)). A gap that many answers show counts for more than one that few answers show."),
            L("The names of the topics come from the AnKing tags, mostly from the chapters of First Aid."),
        ]
    }

    @Environment(\.palette) private var palette

    var body: some View {
        if let worst = topics.first {
            let others = topics.dropFirst().sorted { $0.tally.retention ?? 0 < $1.tally.retention ?? 0 }
            StatsSection(L("Weakest Topics"), source: Self.source) {
                link(worst) { WorstTopic(topic: worst, place: place) }
                ForEach(others) { topic in
                    if topic != others.first { RowLine() }
                    link(topic) {
                        RememberedBar(
                            name: topic.name, icon: topic.system(besides: place)?.icon ?? (place == nil ? .cards : nil),
                            share: topic.tally.retention ?? 0, color: topic.color(in: palette, place: place)
                        )
                    }
                }
                GoalLegend()
            }
        }
    }

    private func link(_ topic: StudyGroup, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink {
            StudyGroupView(group: topic, report: report, model: model)
        } label: {
            label().spoken(topic.spokenName(in: place), topic.tally)
        }
        .buttonStyle(.pressScale)
    }
}

/// What the mark in the bars means.
private struct GoalLegend: View {
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            GoalMark()
            Text("Goal: \(Palette.cardSteps.good.formatted(.percent.precision(.fractionLength(0)))) remembered", bundle: .module)
                .amgiFont(.micro)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding([.horizontal, .bottom], AmgiSpacing.lg)
        .padding(.top, AmgiSpacing.xs)
        .accessibilityElement(children: .combine)
    }
}

private struct WorstTopic: View {
    let topic: StudyGroup
    let place: MedicalSystem?

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let color = topic.color(in: palette, place: place)
        let share = topic.tally.retention ?? 0
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AmgiSpacing.md))
            : AnyLayout(HStackLayout(spacing: AmgiSpacing.lg))
        layout {
            ProgressRing(fraction: share, color: color, lineWidth: 10, mark: Palette.cardSteps.good) {
                AmgiIconView(topic.icon(place: place), size: 48).dynamicTypeSize(.large)
            }
            .frame(width: 100, height: 100)
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text("Start here", bundle: .module)
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.accent)
                Text(topic.name)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                Text("\(share.formatted(.percent.precision(.fractionLength(0)))) remembered", bundle: .module)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                // Why it comes before a topic with a lower share of few answers.
                Text("Your clearest gap, from \(topic.tally.tests) answers", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(AmgiSpacing.lg)
        .background(color.opacity(0.1))
    }
}

private struct RememberedBar: View {
    let name: String
    let icon: AmgiIcon?
    let share: Double
    let color: Color

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            if let icon {
                AmgiIconView(icon, size: 36).dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm) {
                    Text(name)
                        .amgiFont(.bodyEmphasis)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(share, format: .percent.precision(.fractionLength(0)))
                        .amgiFont(.bodyEmphasis, .monospacedDigits)
                }
                .foregroundStyle(palette.textPrimary)
                ThickProgressBar(fraction: share, fill: color)
                .overlay {
                    GeometryReader { bar in
                        GoalMark().position(x: bar.size.width * Palette.cardSteps.good, y: bar.size.height / 2)
                    }
                }
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.md)
    }
}

private struct RowLine: View {
    @Environment(\.palette) private var palette

    var body: some View {
        palette.separator.frame(height: 1).padding(.leading, AmgiSpacing.lg)
    }
}

private struct GoalMark: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Capsule().fill(palette.textPrimary).frame(width: 3, height: 18).accessibilityHidden(true)
    }
}

// MARK: - How a topic looks

extension StudyGroup {
    /// The system to show with the topic; nil if the page already names it.
    func system(besides place: MedicalSystem?) -> MedicalSystem? {
        place.map(systems.contains) == true ? nil : systems.first
    }

    func icon(place: MedicalSystem?) -> AmgiIcon {
        (system(besides: place) ?? place)?.icon ?? .cards
    }

    func color(in palette: Palette, place: MedicalSystem?) -> Color {
        (system(besides: place) ?? place)?.color(in: palette) ?? palette.fill(.accent)
    }

    func spokenName(in place: MedicalSystem?) -> String {
        [name, system(besides: place)?.title].compactMap(\.self).formatted(.list(type: .and, width: .narrow))
    }
}

extension View {
    /// One button of a chart, read as its name and how much is remembered.
    fileprivate func spoken(_ name: String, _ tally: StudyTally) -> some View {
        contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(tally.spokenRetention)
            .accessibilityAddTraits(.isButton)
    }
}

extension StudyTally {
    fileprivate var spokenRetention: String {
        [
            (retention ?? 0).formatted(.percent.precision(.fractionLength(0))),
            L("\(passed) of \(tests) answers right"),
        ].formatted(.list(type: .and, width: .narrow))
    }
}
