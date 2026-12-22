//
//  StatsChartStack.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 20.08.2026.
//

public import SwiftUI
public import AnkiKit

public struct StatsChartStack: View {
    private let graphs: GraphsSnapshot
    private let period: StatsPeriod

    public init(graphs: GraphsSnapshot, period: StatsPeriod) {
        self.graphs = graphs
        self.period = period
    }

    public var body: some View {
        PeriodStatsCard(period: period, today: graphs.today, reviews: graphs.reviews)
        FutureDueChart(futureDue: graphs.futureDue, period: period)
        ReviewsChart(reviews: graphs.reviews, period: period)
        CardCountsChart(cardCounts: graphs.cardCounts)
        IntervalsChart(intervals: graphs.intervals)
        // As in Anki: ease only exists without FSRS, the other two only with it.
        if graphs.fsrs {
            EaseChart(difficulty: graphs.difficulty)
        } else {
            EaseChart(eases: graphs.eases)
        }
        HourlyChart(hours: graphs.hours, period: period)
        ButtonsChart(buttons: graphs.buttons, period: period)
        AddedChart(added: graphs.added, period: period)
        RetentionChart(trueRetention: graphs.trueRetention, period: period)
        if graphs.fsrs {
            RetrievabilityChart(retrievability: graphs.retrievability)
        }
    }
}
