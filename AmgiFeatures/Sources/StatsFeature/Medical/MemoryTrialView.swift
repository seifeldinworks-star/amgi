//
//  MemoryTrialView.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// The way to the test, among the things to improve.
struct MemoryTrialLink: View {
    let digest: StudyDigest

    var body: some View {
        TestLink(
            icon: .brain, title: L("Weak System Test"),
            detail: L("Would FSRS know you better if it knew your weak systems?")
        ) { MemoryTrialView(digest: digest) }
    }
}

struct TestLink<Destination: View>: View {
    let icon: AmgiIcon
    let title: String
    let detail: String
    @ViewBuilder let destination: () -> Destination

    @Environment(\.palette) private var palette

    var body: some View {
        NavigationLink(destination: destination) {
            AmgiCard(cornerRadius: AmgiRadius.inset) {
                HStack(spacing: AmgiSpacing.md) {
                    AmgiIconView(icon, size: 40).dynamicTypeSize(...DynamicTypeSize.xLarge)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(title).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                        Text(detail).amgiFont(.caption).foregroundStyle(palette.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Chevron()
                }
            }
        }
        .buttonStyle(.pressScale)
    }
}

/// Tests on the user's own past whether systems and topics would help FSRS.
/// What counts as passing is on the screen before there is a result.
struct MemoryTrialView: View {
    let digest: StudyDigest

    @Environment(\.palette) private var palette
    @State private var model = MemoryTrialModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                if case .done(let trial, let groups) = model.state {
                    VerdictCard(verdict: trial.verdict, detail: detail(of: trial))
                    RulesSection(checks: trial.checks)
                    NumbersSection(trial: trial)
                    if trial.verdict == .passed { WeakSection(trial: trial, groups: groups) }
                } else {
                    explanation
                    RulesSection(checks: nil)
                }
                runButton
            }
            .padding(AmgiSpacing.lg)
        }
        .background(palette.background)
        .navigationTitle(L("Weak System Test"))
        .navigationBarTitleDisplayMode(.inline)
        .messageAlert(L("Something Went Wrong"), message: $model.errorMessage)
    }

    private func detail(of trial: MemoryTrial) -> String {
        switch trial.verdict {
        case .passed: L("Topics and systems would help FSRS predict your memory.")
        case .failed: L("FSRS alone predicts your memory about as well, so topics and systems have little to add.")
        case .unclear: L("There may be a difference, but it could still be luck. Try again when you have more reviews.")
        case .tooEarly: L("So far there are \(trial.predictions) answers to predict on \(trial.days) days.")
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("FSRS judges every card alone. This test checks whether it would predict your memory better if each answer also taught the topic and the body system of its card.", bundle: .module)
                .foregroundStyle(palette.textPrimary)
            Text("It only reads your past reviews. No card and no date changes, and nothing leaves this device.", bundle: .module)
                .foregroundStyle(palette.textSecondary)
        }
        .amgiFont(.body)
    }

    @ViewBuilder
    private var runButton: some View {
        if model.state == .running {
            ProgressView(L("Going through your reviews...")).frame(maxWidth: .infinity)
        } else {
            Button(model.trial == nil ? L("Run the Test") : L("Run It Again")) {
                Task { await model.run(on: digest) }
            }
            .buttonStyle(AmgiPrimaryButtonStyle())
        }
    }
}

struct VerdictCard: View {
    let verdict: MemoryTrial.Verdict
    let detail: String

    @Environment(\.palette) private var palette

    var body: some View {
        AmgiCard(cornerRadius: AmgiRadius.inset) {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                Text(title)
                    .amgiFont(.sectionHeading)
                    .foregroundStyle(verdict == .passed ? palette.positive : palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).amgiFont(.body).foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var title: String {
        switch verdict {
        case .passed: L("Passed")
        case .failed: L("Not Passed")
        case .unclear: L("Can't Tell Yet")
        case .tooEarly: L("Too Early")
        }
    }
}

/// The conditions, and after the test whether each one is met. The numbers
/// are those at the top of `trial.rs`.
private struct RulesSection: View {
    let checks: MemoryTrial.Checks?

    var body: some View {
        StatsSection(L("What Counts as Passing")) {
            RuleRow(text: L("At least 1,000 answers to predict, on 30 different days"), isMet: checks?.isEnough)
            RuleRow(text: L("At least 0.3% less error than FSRS alone"), isMet: checks?.isBetter)
            RuleRow(text: L("A gain too steady to be luck"), isMet: checks?.isSteady)
            RuleRow(text: L("At least 0.1% less error because of topics and systems"), isMet: checks?.isFromGroups)
        }
    }
}

struct RuleRow: View {
    let text: String
    /// Nil before the test.
    let isMet: Bool?

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm) {
            Image(systemName: isMet.map { $0 ? "checkmark.circle.fill" : "xmark.circle" } ?? "circle")
                .foregroundStyle(isMet == true ? palette.positive : palette.textSecondary)
                .accessibilityHidden(true)
            Text(text).foregroundStyle(palette.textPrimary)
            Spacer(minLength: 0)
        }
        .amgiFont(.body)
        .padding(AmgiSpacing.md)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isMet.map { $0 ? L("Met") : L("Not Met") } ?? "")
    }
}

private struct NumbersSection: View {
    let trial: MemoryTrial

    @Environment(\.palette) private var palette

    var body: some View {
        StatsSection(L("Your Result")) {
            ResultRow(L("Less error than FSRS alone"), trial.gain)
            ResultRow(L("Because of topics and systems"), trial.gainFromGroups)
            ResultRow(L("Answers predicted"), trial.predictions.formatted())
        }
        if trial.weakest.answers > 0 {
            StatsSection(L("In Your Weakest Systems")) {
                ResultRow(L("You remembered"), percent(trial.weakest.recalled))
                ResultRow(L("FSRS expected"), percent(trial.weakest.fsrs))
                ResultRow(L("With topics and systems, expected"), percent(trial.weakest.layers))
            }
            Text(L("These are the systems that looked weakest before their \(trial.weakest.answers) answers were predicted."))
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }
}

struct ResultRow: View {
    private let title: String
    private let value: String
    private let detail: String?

    @Environment(\.palette) private var palette

    init(_ title: String, _ value: String, detail: String? = nil) {
        self.title = title
        self.value = value
        self.detail = detail
    }

    init(_ title: String, _ gain: MemoryTrial.Gain) {
        self.init(
            title, percent(gain.share), detail: L("Very likely between \(percent(gain.low)) and \(percent(gain.high))")
        )
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title).amgiFont(.body).foregroundStyle(palette.textPrimary)
                if let detail { Text(detail).amgiFont(.caption).foregroundStyle(palette.textSecondary) }
            }
            Spacer(minLength: 0)
            Text(value).amgiFont(.bodyEmphasis).monospacedDigit().foregroundStyle(palette.textPrimary)
        }
        .padding(AmgiSpacing.md)
        .accessibilityElement(children: .combine)
    }
}

private func percent(_ share: Double) -> String {
    share.formatted(.percent.precision(.fractionLength(2)))
}

/// Where the cards fade faster than the rest. Shown only after the test has
/// passed: until then nothing says that these numbers are right.
private struct WeakSection: View {
    let trial: MemoryTrial
    let groups: MemoryTrialGroups

    @Environment(\.palette) private var palette

    var body: some View {
        let systems = groups.weakSystems(in: trial)
        let topics = groups.weakTopics(in: trial, limit: 5)
        if !systems.isEmpty || !topics.isEmpty {
            StatsSection(L("Fades Faster Than Your Other Cards")) {
                ForEach(systems, id: \.group) { item in
                    row(item.group.title, icon: item.group.icon, shorter: item.shorter)
                }
                ForEach(topics, id: \.group) { item in
                    row(item.group.name ?? "", icon: item.group.system?.icon ?? .cards, shorter: item.shorter)
                }
            }
        }
    }

    private func row(_ title: String, icon: AmgiIcon, shorter: Double) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            AmgiIconView(icon, size: 40).dynamicTypeSize(...DynamicTypeSize.xLarge)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                Text(L("Lasts about \(shorter.formatted(.percent.precision(.fractionLength(0)))) shorter"))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(AmgiSpacing.md)
        .accessibilityElement(children: .combine)
    }
}
