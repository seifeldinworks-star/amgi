//
//  AddedChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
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
        let steps = steps(in: days)
        let total = steps.last?.total ?? 0
        ChartCard(
            title: L("Cards Added"), icon: .added,
            subtitle: total == 0 ? nil : days.count > 1
                ? L("\(total) cards added, about \(days.dailyAverage(of: total)) a day.")
                : L("\(total) cards added today.")
        ) {
            if total == 0 {
                ChartPlaceholder(text: L("No cards added"))
            } else if days.count > 1 {
                Chart(steps, id: \.day) { step in
                    AreaMark(x: .value(L("Day"), step.day), y: .value(L("Cards"), step.total))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(LinearGradient(
                            colors: [palette.fill(.accent).opacity(0.45), palette.fill(.accent).opacity(0.08)],
                            startPoint: .top, endPoint: .bottom
                        ))
                        .accessibilityHidden(true)
                    LineMark(x: .value(L("Day"), step.day), y: .value(L("Cards"), step.total))
                        .interpolationMethod(.stepEnd)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(palette.fill(.accent))
                        .accessibilityLabel(ChartSpeech.day(step.day))
                        .accessibilityValue(ChartSpeech.count(step.total, .card))
                }
                .chartXScale(domain: days.lowerBound...days.upperBound)
                .chartXAxis {
                    AxisMarks(values: days.dayChartTicks) { _ in
                        AxisGridLine()
                        AxisValueLabel()
                    }
                }
                .frame(height: ChartSize.height)
            }
        }
    }

    /// How many cards had been added by each day: only the days that added some,
    /// and both ends.
    func steps(in days: ClosedRange<Int>) -> [(day: Int, total: Int)] {
        var total = 0
        var steps = days.dayCounts(in: added.added).map { item in
            total += item.count
            return (day: item.day, total: total)
        }
        if steps.first?.day != days.lowerBound { steps.insert((days.lowerBound, 0), at: 0) }
        if steps.last?.day != days.upperBound { steps.append((days.upperBound, total)) }
        return steps
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    AddedChart(added: .sample, period: .month)
        .padding()
}
#endif
