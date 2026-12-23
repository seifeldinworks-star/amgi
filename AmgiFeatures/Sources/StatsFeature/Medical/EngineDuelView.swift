//
//  EngineDuelView.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import Charts
import Dependencies
import SwiftUI
import Theme
import UI

/// The way to the comparison, among the things to improve.
struct EngineDuelLink: View {
    let model: MedicalStatsModel

    @Environment(\.palette) private var palette

    var body: some View {
        NavigationLink {
            EngineDuelView(model: model)
        } label: {
            AmgiCard(cornerRadius: AmgiRadius.inset) {
                HStack(spacing: AmgiSpacing.md) {
                    AmgiIconView(.bolt, size: 40).dynamicTypeSize(...DynamicTypeSize.xLarge)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(L("FSRS or RWKV")).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                        Text(
                            model.usesRwkv
                                ? L("RWKV predicts your memory better, so these statistics use it.")
                                : L("Which one knows your memory better?")
                        )
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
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

/// Compares the two engines on the user's own past. What counts as passing is
/// on the screen before there is a result.
struct EngineDuelView: View {
    @Bindable var model: MedicalStatsModel

    @Dependency(\.collectionStore) private var store
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                if let duel = model.duel {
                    VerdictCard(verdict: duel.known.verdict, detail: detail(of: duel))
                    if duel.known.verdict != .tooEarly {
                        jobs(duel)
                        PeriodsChart(periods: duel.known.periods)
                        if duel.comingBack.answers > 0 { ComingBackChart(back: duel.comingBack) }
                    }
                    rules(L("Knowing What You Remember"), duel.known.checks)
                    rules(L("Setting the Next Date"), duel.dates.checks)
                    StatsSection(L("Your Result")) {
                        ResultRow(L("Answers predicted"), duel.predictions.formatted())
                        if duel.sure.answers > 0 {
                            ResultRow(
                                L("Known when RWKV was sure"), short(duel.sure.recalled),
                                detail: L("The latest \(duel.sure.answers) cards it was at least \(short(EngineDuel.Sure.chance)) sure of. While that comes true, such cards can wait in your session.")
                            )
                        }
                    }
                } else {
                    explanation
                    rules(L("What Counts as Passing"), nil)
                }
                button
                Text("RWKV was made by the open-spaced-repetition community and trained on the reviews of many Anki users. Its authors allow personal use and research.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(AmgiSpacing.lg)
        }
        .background(palette.background)
        .navigationTitle(L("FSRS or RWKV"))
        .navigationBarTitleDisplayMode(.inline)
        .messageAlert(L("Something Went Wrong"), message: $model.errorMessage)
    }

    private func detail(of duel: EngineDuel) -> String {
        switch duel.known.verdict {
        case .passed: L("RWKV predicts your memory better. It is tested again every day, and FSRS takes over if it falls behind.")
        case .failed: L("FSRS predicts your memory at least as well.")
        case .unclear: L("There may be a difference, but it could still be luck. FSRS stays until it is clear.")
        case .tooEarly: L("So far there are \(duel.predictions) answers to predict on \(duel.days) days.")
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("FSRS sums up a card in a few numbers. RWKV is a small neural network that also remembers your other cards, your days and your breaks. This compares how well both would have predicted your past answers.", bundle: .module)
                .foregroundStyle(palette.textPrimary)
            Text("Where RWKV proves better, it takes over: it says what you know now and sets the next date of each card you answer. Remove it and FSRS does both again.", bundle: .module)
                .foregroundStyle(palette.textPrimary)
            Text("The network comes from GitHub. Your reviews stay on this device.", bundle: .module)
                .foregroundStyle(palette.textSecondary)
        }
        .amgiFont(.body)
    }

    /// Each job goes to the engine that is proven to be better at it.
    private func jobs(_ duel: EngineDuel) -> some View {
        func winner(_ contest: EngineDuel.Contest) -> String { contest.verdict == .passed ? "RWKV" : "FSRS" }
        return StatsSection(L("Who Does What")) {
            ResultRow(
                L("Knows what you remember now"), winner(duel.known),
                detail: L("For the medical statistics and the cards picked for you.")
            )
            ResultRow(L("Less error than FSRS alone"), duel.known.gain)
            ResultRow(
                L("Sets the next date of a card"), duel.isFsrsOn ? winner(duel.dates) : L("Neither"),
                detail: duel.isFsrsOn
                    ? L("Whenever you answer a card, in every deck and with its deck options. The dates your cards have already stay.")
                    : L("FSRS is off in the deck options, so Anki's older rules set all dates.")
            )
            ResultRow(L("Less error than FSRS alone"), duel.dates.gain)
        }
    }

    /// The numbers are those at the top of `trial.rs`.
    private func rules(_ title: String, _ checks: EngineDuel.Checks?) -> some View {
        StatsSection(title) {
            RuleRow(text: L("At least 1,000 answers to predict, on 30 different days"), isMet: checks?.isEnough)
            RuleRow(text: L("At least 0.3% less error than FSRS alone"), isMet: checks?.isBetter)
            RuleRow(text: L("A gain too steady to be luck"), isMet: checks?.isSteady)
            RuleRow(text: L("Still ahead on your newest answers"), isMet: checks?.isCurrent)
        }
    }

    @ViewBuilder
    private var button: some View {
        let query = model.query(at: store.generation)
        if model.isLoading {
            ProgressView(L("Going through your reviews...")).frame(maxWidth: .infinity)
        } else if model.duel == nil {
            Button(L("Download RWKV (1.4 MB)")) { Task { await model.downloadRwkv(for: query) } }
                .buttonStyle(AmgiPrimaryButtonStyle())
        } else {
            Button(L("Remove RWKV"), role: .destructive) { Task { await model.removeRwkv(for: query) } }
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - The parts

private struct VerdictCard: View {
    let verdict: EngineDuel.Verdict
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

private struct RuleRow: View {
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

private struct ResultRow: View {
    private let title: String
    private let value: String
    private let detail: String?

    @Environment(\.palette) private var palette

    init(_ title: String, _ value: String, detail: String? = nil) {
        self.title = title
        self.value = value
        self.detail = detail
    }

    init(_ title: String, _ gain: EngineDuel.Gain) {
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

// MARK: - Charts

private struct PeriodsChart: View {
    /// The oldest first.
    let periods: [Double]

    @Environment(\.palette) private var palette

    var body: some View {
        StatsSection(L("Less Error Than FSRS")) {
            Chart(Array(periods.enumerated()), id: \.offset) { place, gain in
                BarMark(x: .value(L("Period"), "\(place + 1)"), y: .value(L("Less error"), gain))
                    .foregroundStyle(palette.fill(gain > 0 ? .positive : .danger))
                    .cornerRadius(AmgiSpacing.xs)
                    .annotation(position: gain > 0 ? .top : .bottom) {
                        Text(short(gain)).amgiFont(.caption).foregroundStyle(palette.textPrimary)
                    }
                    .accessibilityLabel(L("Period \(place + 1) of \(periods.count)"))
                    .accessibilityValue(short(gain))
            }
            .chartYAxis(.hidden)
            .frame(height: 160)
            .padding(AmgiSpacing.md)
        }
        Text("Your past in \(periods.count) parts, the newest on the right. A bar above zero means that RWKV was closer to the truth.", bundle: .module)
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
    }
}

private struct ComingBackChart: View {
    let back: EngineDuel.ComingBack

    @Environment(\.palette) private var palette

    var body: some View {
        let bars = [
            (L("You remembered"), back.recalled, palette.fill(.positive)),
            (L("RWKV expected"), back.rwkv, palette.fill(.accent)),
            (L("FSRS expected"), back.fsrs, palette.fill(.warning)),
        ]
        StatsSection(L("After a Break")) {
            Chart(bars, id: \.0) { name, share, color in
                BarMark(x: .value(L("Remembered"), share), y: .value("", name))
                    .foregroundStyle(color)
                    .cornerRadius(AmgiSpacing.xs)
                    .annotation(position: .overlay, alignment: .trailing) {
                        Text(short(share)).amgiFont(.captionBold).foregroundStyle(palette.background)
                    }
                    .accessibilityLabel(name)
                    .accessibilityValue(short(share))
            }
            .chartXScale(domain: 0...1)
            .chartXAxis(.hidden)
            .frame(height: 150)
            .padding(AmgiSpacing.md)
        }
        Text("The \(back.answers) answers of your first ten study days after a break of two weeks or more.", bundle: .module)
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
    }
}

private func short(_ share: Double) -> String {
    share.formatted(.percent.precision(.fractionLength(0...1)))
}

private func percent(_ share: Double) -> String {
    share.formatted(.percent.precision(.fractionLength(2)))
}
