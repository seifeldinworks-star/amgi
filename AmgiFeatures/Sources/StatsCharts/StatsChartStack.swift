//
//  StatsChartStack.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import Theme
public import SwiftUI
public import AnkiKit

public struct StatsChartStack: View {
    private let graphs: GraphsSnapshot
    private let period: StatsPeriod
    private let year: GraphsSnapshot?
    private let target: Double?

    /// - Parameter year: the last 365 days, for how things were before.
    /// - Parameter target: the share the scheduler aims for, where it is known.
    public init(graphs: GraphsSnapshot, period: StatsPeriod, year: GraphsSnapshot? = nil, target: Double? = nil) {
        self.graphs = graphs
        self.period = period
        self.year = year
        self.target = target
    }

    public var body: some View {
        ChartGroupTitle(title: L("What You Remember"))
        MemoryCard(retention: RetentionSummary(graphs, year: year, period: period), target: target)
        if graphs.fsrs {
            RetrievabilityChart(retrievability: graphs.retrievability)
            ForgettingCurveChart(stability: graphs.stability, fading: graphs.fading)
        }
        RetentionChart(trueRetention: graphs.trueRetention, period: period, target: target)
        ButtonsChart(buttons: graphs.buttons, period: period)

        ChartGroupTitle(title: L("How You Study"))
        PeriodStatsCard(period: period, today: graphs.today, reviews: graphs.reviews)
        ReviewsChart(reviews: graphs.reviews, period: period)
        HourlyChart(hours: graphs.hours, period: period)

        ChartGroupTitle(title: L("What Is Coming"))
        FutureDueChart(futureDue: graphs.futureDue, period: period)
        IntervalsChart(intervals: graphs.intervals)

        ChartGroupTitle(title: L("Your Cards"))
        CardCountsChart(cardCounts: graphs.cardCounts)
        // As in Anki: ease only exists without FSRS, difficulty only with it.
        if graphs.fsrs {
            EaseChart(difficulty: graphs.difficulty)
        } else {
            EaseChart(eases: graphs.eases)
        }
        AddedChart(added: graphs.added, period: period)
    }
}

private struct ChartGroupTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .amgiFont(.sectionHeading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, AmgiSpacing.sm)
            .accessibilityAddTraits(.isHeader)
    }
}
