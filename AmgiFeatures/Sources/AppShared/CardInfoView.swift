//
//  CardInfoView.swift
//  AppShared
//

import AnkiKit
import Charts
import SwiftUI
import Theme
import UI

/// One card's numbers and every answer given to it.
struct CardInfoView: View {
    @State private var model: CardInfoModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    init(cardId: CardID) {
        _model = State(initialValue: CardInfoModel(cardId: cardId))
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background)
                .navigationTitle(L("Card Info"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done")) { dismiss() }
                    }
                }
        }
        .task(id: model.cardId) { await model.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
        case .loaded(let info):
            List {
                if model.cards.count > 1 { cardPicker }
                CardInfoSections(info: info, rwkv: model.rwkv)
            }
            .scrollContentBackground(.hidden)
        case .failed(let message):
            ContentUnavailableView {
                Label(L("Couldn’t load the card"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
        }
    }

    /// A note with two sides or several blanks has a card for each.
    private var cardPicker: some View {
        Picker(L("Card of this note"), selection: $model.cardId) {
            ForEach(Array(model.cards.enumerated()), id: \.element) { index, card in
                Text("Card \(index + 1) of \(model.cards.count)", bundle: .module).tag(card)
            }
        }
        .amgiFont(.body)
        .listRowBackground(palette.surfaceElevated)
    }
}

private struct CardInfoSections: View {
    let info: CardInfo
    let rwkv: RwkvCard?

    @Environment(\.palette) private var palette

    var body: some View {
        if info.usesFSRS {
            if let rwkv { rwkvSection(rwkv) }
            memorySection
        }
        scheduleSection
        cardSection
        historySection
    }

    /// The same numbers as those of FSRS below, so that both can be compared.
    private func rwkvSection(_ card: RwkvCard) -> some View {
        Section {
            row(L("Retrievability"), CardInfoText.percent(card.recall))
            row(L("Stability"), card.curve.map { CardInfoText.stability($0.lasts) })
            row(L("Date set by"), card.dateBy.map { $0 == .rwkv ? "RWKV" : "FSRS" })
            if let curve = card.curve { CardCurveChart(curve: curve, since: card.since) }
            if card.curve == nil, info.reviews == 0 { note(L("RWKV starts with the first answer.")) }
        } header: {
            Text("Memory (RWKV)", bundle: .module)
        } footer: {
            if card.curve != nil {
                Text("The curve is what RWKV expected at your latest answer. Its retrievability is for today and counts everything you have studied since.", bundle: .module)
            }
        }
        .listRowBackground(palette.surfaceElevated)
    }

    private var memorySection: some View {
        Section {
            row(L("Retrievability"), CardInfoText.percent(info.retrievability))
            row(L("Stability"), info.memory.map { CardInfoText.span($0.stability * 86_400) })
            row(L("Difficulty"), CardInfoText.percent(info.memory?.difficultyFraction))
            row(L("Desired retention"), CardInfoText.percent(info.desiredRetention))
            if info.memory == nil { note(L("FSRS starts with the first answer.")) }
        } header: {
            Text("Memory (FSRS)", bundle: .module)
        } footer: {
            if info.memory != nil {
                Text("Retrievability is the chance that you recall this card now. Stability is how long it takes for that chance to fall to 90 percent.", bundle: .module)
            }
        }
        .listRowBackground(palette.surfaceElevated)
    }

    private var scheduleSection: some View {
        Section {
            row(L("Due"), info.due.map(CardInfoText.day))
            row(L("Place among new cards"), info.position?.formatted())
            row(L("Interval"), info.intervalDays > 0 ? CardInfoText.span(Double(info.intervalDays) * 86_400) : nil)
            if !info.usesFSRS, info.ease > 0 { row(L("Ease"), CardInfoText.percent(info.ease / 100)) }
            row(L("Added"), CardInfoText.day(info.added))
            row(L("First review"), info.firstReview.map(CardInfoText.day))
            row(L("Latest review"), info.latestReview.map(CardInfoText.day))
            row(L("Reviews"), info.reviews.formatted())
            row(L("Lapses"), info.lapses.formatted())
            if info.totalSeconds > 0 {
                row(L("Average time"), CardInfoText.span(info.averageSeconds))
                row(L("Total time"), CardInfoText.span(info.totalSeconds))
            }
        } header: {
            Text("Schedule", bundle: .module)
        }
        .listRowBackground(palette.surfaceElevated)
    }

    private var cardSection: some View {
        Section {
            row(L("Deck"), info.deck)
            row(L("Home deck"), info.homeDeck)
            row(L("Preset"), info.preset)
            row(L("Note type"), info.notetype)
            row(L("Card type"), info.template)
        } header: {
            Text("Card", bundle: .module)
        }
        .listRowBackground(palette.surfaceElevated)
    }

    private var historySection: some View {
        Section {
            if info.history.isEmpty { note(L("No reviews yet.")) }
            ForEach(Array(info.history.enumerated()), id: \.offset) { CardReviewRow(review: $0.element) }
        } header: {
            Text("Review history", bundle: .module)
        }
        .listRowBackground(palette.surfaceElevated)
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String?) -> some View {
        if let value {
            LabeledContent {
                Text(value)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
            } label: {
                Text(title).foregroundStyle(palette.textSecondary)
            }
            .amgiFont(.body)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .amgiFont(.body)
            .foregroundStyle(palette.textSecondary)
    }
}

/// How the chance to know the card falls after the latest answer.
private struct CardCurveChart: View {
    let curve: ForgettingCurve
    let since: Double?

    @Environment(\.palette) private var palette

    var body: some View {
        Chart {
            ForEach(Array(curve.points.enumerated()), id: \.offset) { _, point in
                LineMark(x: .value(L("Day"), point.day), y: .value(L("Remembered"), point.recall * 100))
                    .foregroundStyle(palette.fill(.accent))
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            RuleMark(y: .value(L("Remembered"), 90))
                .foregroundStyle(palette.textTertiary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            if let since, since >= 1 {
                RuleMark(x: .value(L("Day"), since))
                    .foregroundStyle(palette.textTertiary)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("Today", bundle: .module).amgiFont(.caption).foregroundStyle(palette.textSecondary)
                    }
            }
        }
        .chartYScale(domain: 0...100)
        .chartXScale(domain: 0...curve.span)
        .chartYAxis {
            AxisMarks(values: [0, 50, 90]) { value in
                AxisGridLine()
                AxisValueLabel { Text(CardInfoText.percent((value.as(Double.self) ?? 0) / 100) ?? "") }
            }
        }
        .chartXAxisLabel(L("Days after the latest answer"))
        .frame(height: 170)
        .padding(.vertical, AmgiSpacing.sm)
        // The rows above say it in numbers.
        .accessibilityHidden(true)
    }
}

private struct CardReviewRow: View {
    let review: CardInfo.Review

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(review.date.formatted(date: .abbreviated, time: .shortened))
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                Text(review.kind.title)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: AmgiSpacing.sm)
            VStack(alignment: .trailing, spacing: AmgiSpacing.xxs) {
                if let rating = review.rating {
                    Text(rating.title)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(color(of: rating))
                }
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []
        if review.interval > 0 { parts.append(L("Next after \(CardInfoText.span(Double(review.interval)))")) }
        if review.secondsTaken >= 1 { parts.append(L("Took \(CardInfoText.span(review.secondsTaken))")) }
        return parts.joined(separator: "\n")
    }

    private func color(of rating: Rating) -> Color {
        switch rating {
        case .again: palette.danger
        case .hard: palette.warning
        case .good: palette.positive
        case .easy: palette.info
        }
    }
}

private extension Rating {
    var title: String {
        switch self {
        case .again: L("Again")
        case .hard: L("Hard")
        case .good: L("Good")
        case .easy: L("Easy")
        }
    }
}

private extension CardInfo.Review.Kind {
    var title: String {
        switch self {
        case .learning: L("Learning")
        case .review: L("Review")
        case .relearning: L("Relearning")
        case .filtered: L("Studied in a filtered deck")
        case .manual: L("Due date changed by hand")
        case .rescheduled: L("Rescheduled")
        }
    }
}

enum CardInfoText {
    static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    static func percent(_ fraction: Double?) -> String? {
        fraction?.formatted(.percent.precision(.fractionLength(0)))
    }

    /// RWKV gives a weak card less than a day.
    static func stability(_ days: Double) -> String { days < 1 ? L("Less than a day") : span(days * 86_400) }

    /// The two biggest units, such as "1 month, 14 days".
    static func span(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = seconds < 86_400 ? [.hour, .minute, .second] : [.year, .month, .day]
        return formatter.string(from: seconds) ?? ""
    }
}

#if DEBUG

#Preview {
    CardInfoView(cardId: CardID(1))
}
#endif
