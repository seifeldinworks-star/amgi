//
//  FutureDueChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import Charts
public import AnkiKit

public struct FutureDueChart: View {
    let futureDue: FutureDueSeries
    let period: StatsPeriod

    public init(futureDue: FutureDueSeries, period: StatsPeriod) {
        self.futureDue = futureDue
        self.period = period
    }

    @Environment(\.palette) private var palette
    @State private var includeBacklog = false
    @ScaledMetric(relativeTo: .caption) private var chartHeight = ChartSize.height

    private var cappedChartHeight: CGFloat { min(chartHeight, 270) }

    private func totalDue(_ data: [(day: Int, count: Int)]) -> Int {
        data.reduce(0) { $0 + $1.count }
    }

    private func dueTomorrow(_ data: [(day: Int, count: Int)]) -> Int {
        data.first(where: { $0.day == 1 })?.count ?? 0
    }

    public var body: some View {
        let days = period.dueDays(in: futureDue.futureDue.keys, includeBacklog: includeBacklog)
        let filteredData = days.dayCounts(in: futureDue.futureDue)
        ChartCard(title: L("Future Due")) {
            if filteredData.isEmpty {
                ChartPlaceholder(text: L("No cards due"), height: cappedChartHeight)
            } else {
                Chart(filteredData, id: \.day) { item in
                    BarMark(
                        x: .value(L("Day"), item.day),
                        y: .value(L("Cards"), item.count)
                    )
                    .foregroundStyle(item.day < 0 ? palette.fill(.danger).gradient : palette.fill(.info).gradient)
                    .accessibilityLabel(
                        item.day < 0
                            ? L("\(ChartSpeech.day(item.day)), overdue")
                            : ChartSpeech.day(item.day)
                    )
                    .accessibilityValue(ChartSpeech.count(item.count, .card))
                }
                .chartXScale(domain: days.dayChartDomain)
                .chartXAxis {
                    AxisMarks(values: days.dayChartTicks) { _ in
                        AxisGridLine()
                        AxisValueLabel(collisionResolution: .greedy)
                    }
                }
                .frame(height: cappedChartHeight)
            }

            if futureDue.haveBacklog {
                Toggle(L("Include Backlog"), isOn: $includeBacklog)
                    .amgiFont(.caption)
            }

            let total = totalDue(filteredData)
            ChartFooter(items: [
                (L("Total"), total.formatted()),
                (L("Avg/day"), days.dailyAverage(of: total)),
                (L("Tomorrow"), dueTomorrow(filteredData).formatted()),
                (L("Daily Load"), futureDue.dailyLoad.formatted()),
            ])
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    FutureDueChart(futureDue: .sample, period: .month)
        .padding()
}
#endif
