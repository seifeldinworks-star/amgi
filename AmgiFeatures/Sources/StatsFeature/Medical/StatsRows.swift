//
//  StatsRows.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import StatsCharts
import SwiftUI
import Theme
import UI

struct StatsSection<Rows: View>: View {
    private let title: String
    private let source: [String]
    private let rows: Rows

    /// - Parameter source: where the rows come from, in paragraphs.
    init(_ title: String, source: [String] = [], @ViewBuilder rows: () -> Rows) {
        self.title = title
        self.source = source
        self.rows = rows()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            StatsHeading(title, source: source)
            AmgiCard(cornerRadius: AmgiRadius.inset, contentInsets: EdgeInsets()) {
                VStack(spacing: 0) { rows }
            }
        }
    }
}

/// The title of a section, with a button that says where its contents come from.
struct StatsHeading: View {
    private let title: String
    private let source: [String]

    init(_ title: String, source: [String] = []) {
        self.title = title
        self.source = source
    }

    @Environment(\.palette) private var palette
    @State private var isExplaining = false

    var body: some View {
        HStack {
            Text(title)
                .amgiFont(.captionBold)
                .textCase(.uppercase)
                .foregroundStyle(palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if !source.isEmpty {
                Button { isExplaining = true } label: {
                    Text("Based on what?", bundle: .module)
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.accent)
                        // Easy to hit without pushing the section apart.
                        .padding(AmgiSpacing.md)
                        .contentShape(Rectangle())
                        .padding(-AmgiSpacing.md)
                }
                .buttonStyle(.plain)
                .accessibilityHint(title)
            }
        }
        .sheet(isPresented: $isExplaining) { SourceSheet(title: title, paragraphs: source) }
    }
}

private struct SourceSheet: View {
    let title: String
    let paragraphs: [String]

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                    ForEach(paragraphs, id: \.self) { Text($0) }
                }
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AmgiSpacing.lg)
            }
            .background(palette.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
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
                AmgiIconView(system.icon, size: 28)
            }
            .frame(width: 52, height: 52)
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
    /// The system whose page the row is on, which the row does not repeat.
    var place: MedicalSystem?

    @Environment(\.palette) private var palette

    var body: some View {
        let tally = topic.tally
        NavigationLink {
            StudyGroupView(group: topic, report: report, model: model)
        } label: {
            HStack(spacing: AmgiSpacing.md) {
                if let system = topic.system(besides: place) {
                    AmgiIconView(system.icon, size: 32).dynamicTypeSize(...DynamicTypeSize.xLarge)
                }
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(topic.name)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    Text("\(tally.started) of \(tally.cards) cards started", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if tally.tests >= StudyTally.testsToJudgeTopic {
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

        fileprivate var steps: (good: Double, fair: Double) { self == .cards ? Palette.cardSteps : (0.7, 0.55) }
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

extension MedicalSystem {
    /// The colour that goes with the picture. A theme without deck colours
    /// shows every system in its accent.
    func color(in palette: Palette) -> Color {
        let place = switch self {
        case .eyesEarsNoseThroat, .immunology, .publicHealth: 0
        case .neurology, .biochemistry, .pathology: 1
        case .respiratory, .renal, .reproductive: 2
        case .gastrointestinal, .musculoskeletal, .dermatology, .pediatrics: 3
        case .surgery: 4
        case .microbiology, .physiology: 5
        case .psychiatry, .anatomy: 6
        case .cardiovascular, .endocrine, .hematology, .pharmacology, .emergency: 7
        }
        return palette.deckColor(place) ?? palette.fill(.accent)
    }
}
