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

    var body: some View {
        TestLink(
            icon: .bolt, title: L("FSRS or RWKV"),
            detail: model.usesRwkv
                ? L("RWKV predicts your memory better, so these statistics use it.")
                : L("Which one knows your memory better?")
        ) { EngineDuelView(model: model) }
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
                        PromisesChart(promises: duel.promises, setsDates: duel.dates.verdict == .passed)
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

/// Whether the chances behind the dates come true.
private struct PromisesChart: View {
    let promises: EngineDuel.Promises
    /// Whether RWKV does it, and not FSRS.
    let setsDates: Bool

    @Environment(\.palette) private var palette

    private struct Bar: Identifiable {
        let id: Int
        let group: String
        let name: String
        let share: Double
        let color: Color
    }

    var body: some View {
        // A handful of answers says more about luck.
        let shown = (setsDates ? promises.rwkv : promises.fsrs).filter { $0.answers >= 20 }
        if !shown.isEmpty {
            StatsSection(L("Promise and Reality")) {
                Chart(bars(shown)) { bar in
                    BarMark(x: .value(L("Promised"), bar.group), y: .value(L("Remembered"), bar.share))
                        .foregroundStyle(bar.color)
                        .position(by: .value(L("Type"), bar.name))
                        .cornerRadius(AmgiSpacing.xs)
                        .annotation(position: .top) {
                            Text(whole(bar.share)).amgiFont(.caption).foregroundStyle(palette.textPrimary)
                        }
                }
                .chartYScale(domain: 0...1.08)
                .chartYAxis(.hidden)
                .chartXAxis(.hidden)
                .chartForegroundStyleScale([promised: promisedColor, came: cameColor])
                .chartLegend(position: .bottom, alignment: .leading)
                .frame(height: 200)
                .padding(AmgiSpacing.md)
                // The chart itself reads both bars as one sum.
                .accessibilityChildren {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, promise in
                        Text(verbatim: "\(promised) \(whole(promise.promised)), \(came) \(whole(promise.recalled))")
                    }
                }
                ResultRow(L("RWKV is off by"), points(promises.rwkv.miss))
                ResultRow(L("FSRS is off by"), points(promises.fsrs.miss))
            }
            Text(
                setsDates
                    ? L("At each answer RWKV says how likely you will know the card when it comes back. Your past answers show how often that came true, from the least likely cards to the most likely.")
                    : L("At each answer FSRS says how likely you will know the card when it comes back. Your past answers show how often that came true, from the least likely cards to the most likely.")
            )
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
        }
    }

    private var promised: String { L("Promised") }
    private var came: String { L("You remembered") }
    private var promisedColor: Color { palette.fill(setsDates ? .info : .warning) }
    private var cameColor: Color { palette.fill(.positive) }

    private func bars(_ shown: [EngineDuel.Promise]) -> [Bar] {
        shown.enumerated().flatMap { place, promise in
            [
                Bar(id: place * 2, group: "\(place)", name: promised, share: promise.promised, color: promisedColor),
                Bar(id: place * 2 + 1, group: "\(place)", name: came, share: promise.recalled, color: cameColor),
            ]
        }
    }

    private func whole(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }

    private func points(_ miss: Double) -> String {
        L("\((miss * 100).formatted(.number.precision(.fractionLength(0...1)))) points")
    }
}

private struct ComingBackChart: View {
    let back: EngineDuel.ComingBack

    @Environment(\.palette) private var palette

    var body: some View {
        let bars = [
            (L("You remembered"), back.recalled, palette.fill(.positive)),
            (L("RWKV expected"), back.rwkv, palette.fill(.info)),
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
