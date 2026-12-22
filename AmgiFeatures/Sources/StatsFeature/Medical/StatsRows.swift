//
//  StatsRows.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

struct StatsSection<Rows: View>: View {
    private let title: String
    private let rows: Rows

    init(_ title: String, @ViewBuilder rows: () -> Rows) {
        self.title = title
        self.rows = rows()
    }

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(title)
                .amgiFont(.captionBold)
                .textCase(.uppercase)
                .foregroundStyle(palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            AmgiCard(cornerRadius: AmgiRadius.inset, contentInsets: EdgeInsets()) {
                VStack(spacing: 0) { rows }
            }
        }
    }
}

struct SystemLink: View {
    let system: MedicalSystem
    let group: StudyGroup
    let report: StudyReport
    let model: MedicalStatsModel

    var body: some View {
        let tally = group.tally
        NavigationLink {
            StudyGroupView(group: group, system: system, report: report, model: model)
        } label: {
            SystemRow(
                system: system,
                share: tally.cards > 0 ? Double(tally.started) / Double(tally.cards) : 0,
                caption: tally.started > 0
                    ? L("\(tally.started) of \(tally.cards) started, \((tally.recall ?? 0).formatted(.percent.precision(.fractionLength(0)))) known now")
                    : L("\(tally.started) of \(tally.cards) cards started"),
                grade: PercentLabel(value: tally.isJudged ? tally.retention : nil, scale: .cards, change: tally.change)
            )
        }
        .buttonStyle(.pressScale)
    }
}

/// One system: its picture in a ring of how far it is, and how well it goes.
struct SystemRow: View {
    let system: MedicalSystem
    let share: Double
    let caption: String
    let grade: PercentLabel

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            ProgressRing(fraction: share, color: system.color(in: palette), lineWidth: 5) {
                Image(systemName: system.symbol)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(system.color(in: palette))
                    .accessibilityHidden(true)
            }
            .frame(width: 48, height: 48)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text(system.title)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(caption)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            grade
        }
        .padding(AmgiSpacing.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct TopicLink: View {
    let topic: StudyGroup
    let report: StudyReport
    let model: MedicalStatsModel
    /// Whether the row is about the high-yield cards that were never seen.
    var showsUnseen = false
    /// The system whose page the row is on, which the row does not repeat.
    var place: MedicalSystem?

    @Environment(\.palette) private var palette

    var body: some View {
        let tally = topic.tally
        NavigationLink {
            StudyGroupView(group: topic, report: report, model: model)
        } label: {
            HStack(spacing: AmgiSpacing.md) {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(topic.name)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    if let system = topic.systems.first, system != place {
                        Label(system.title, systemImage: system.symbol)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Text(
                        showsUnseen ? L("\(tally.highYield - tally.highYieldStarted) high-yield cards to start")
                            : tally.tests > 0 ? L("\(tally.passed) of \(tally.tests) answers right")
                            : L("\(tally.started) of \(tally.cards) cards started")
                    )
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if !showsUnseen, tally.tests >= StudyTally.testsToJudgeTopic {
                    PercentLabel(value: tally.retention, scale: .cards)
                }
                Chevron()
            }
            .padding(AmgiSpacing.md)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.pressScale)
    }
}

struct Chevron: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: "chevron.right")
            .amgiFont(.captionBold)
            .foregroundStyle(palette.textSecondary)
            .accessibilityHidden(true)
    }
}

/// A share in percent, coloured by how good it is.
struct PercentLabel: View {
    /// What counts as good. Cards come back when 90% should be known; the
    /// questions of a bank are far harder.
    enum Scale {
        case cards, questions

        fileprivate var steps: (good: Double, fair: Double) { self == .cards ? (0.9, 0.8) : (0.7, 0.55) }

        func fill(_ value: Double, in palette: Palette) -> Color {
            let value = (value * 100).rounded() / 100
            return palette.fill(value >= steps.good ? .positive : value >= steps.fair ? .warning : .danger)
        }
    }

    let value: Double?
    /// Nil for a share that is neither good nor bad.
    let scale: Scale?
    var change: Double?
    var font = AmgiFont.bodyEmphasis

    @Environment(\.palette) private var palette

    var body: some View {
        // As shown, so that equal numbers have equal colours.
        if let value = value.map({ ($0 * 100).rounded() / 100 }) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .amgiFont(font)
                    .foregroundStyle(color(of: value))
                if let change = change.map({ Int(($0 * 100).rounded()) }), change != 0 {
                    Text(verbatim: "\(change > 0 ? "▲" : "▼") \(abs(change))")
                        .amgiFont(.micro)
                        .foregroundStyle(change > 0 ? palette.positive : palette.danger)
                        .accessibilityLabel(change > 0 ? L("Up \(change) points") : L("Down \(-change) points"))
                }
            }
            .monospacedDigit()
        } else {
            Text(verbatim: "–")
                .amgiFont(font)
                .foregroundStyle(palette.textSecondary)
                .accessibilityLabel(L("Too few answers"))
        }
    }

    private func color(of value: Double) -> Color {
        guard let steps = scale?.steps else { return palette.textPrimary }
        return value >= steps.good ? palette.positive : value >= steps.fair ? palette.warning : palette.danger
    }
}

struct StatsIcon: View {
    let symbol: String
    let color: Color

    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: symbol)
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.label(on: color))
            .frame(width: 40, height: 40)
            .background(color, in: RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension MedicalSystem {
    func color(in palette: Palette) -> Color {
        palette.deckColor(Self.allCases.firstIndex(of: self) ?? 0) ?? palette.fill(.accent)
    }
}
