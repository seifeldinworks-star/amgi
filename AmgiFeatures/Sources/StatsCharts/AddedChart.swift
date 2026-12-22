//
//  AddedChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import Charts
public import AnkiKit

public struct AddedChart: View {
    let added: AddedSeries
    let period: StatsPeriod

    public init(added: AddedSeries, period: StatsPeriod) {
        self.added = added
        self.period = period
    }

    @Environment(\.palette) private var palette

    public var body: some View {
        let days = period.pastDays(in: added.added.keys)
        let filteredData = days.dayCounts(in: added.added)
        let totalAdded = filteredData.reduce(0) { $0 + $1.count }
        ChartCard(title: L("Cards Added")) {
            if filteredData.isEmpty {
                ChartPlaceholder(text: L("No cards added"))
            } else {
                Chart(filteredData, id: \.day) { item in
                    BarMark(
                        x: .value(L("Day"), item.day),
                        y: .value(L("Cards"), item.count)
                    )
                    .foregroundStyle(palette.fill(.accent).gradient)
                    .accessibilityLabel(ChartSpeech.day(item.day))
                    .accessibilityValue(ChartSpeech.count(item.count, .card))
                }
                .chartXScale(domain: days.dayChartDomain)
                .chartXAxis {
                    AxisMarks(values: days.dayChartTicks) { _ in
                        AxisGridLine()
                        AxisValueLabel()
                    }
                }
                .frame(height: ChartSize.height)
            }

            ChartFooter(items: [
                (L("Total"), totalAdded.formatted()),
                (L("Avg/day"), days.dailyAverage(of: totalAdded)),
            ])
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    AddedChart(added: .sample, period: .month)
        .padding()
}
#endif
