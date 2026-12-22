//
//  FutureDueChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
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

    /// What comes after tomorrow, spread over the days of the period.
    private func headline(_ days: ClosedRange<Int>) -> String? {
        let tomorrow = futureDue.futureDue[1] ?? 0
        guard days.upperBound > 1 else { return nil }
        let later = (2...days.upperBound).reduce(0) { $0 + (futureDue.futureDue[$1] ?? 0) }
        let perDay = Int((Double(later) / Double(days.upperBound - 1)).rounded())
        return L("\(tomorrow) cards tomorrow, then about \(perDay) a day.")
    }

    public var body: some View {
        let days = period.dueDays(in: futureDue.futureDue.keys, includeBacklog: includeBacklog)
        let total = days.dayCounts(in: futureDue.futureDue).reduce(0) { $0 + $1.count }
        ChartCard(title: L("Future Due"), icon: .forecast, subtitle: total > 0 ? headline(days) : nil) {
            if total == 0 {
                ChartPlaceholder(text: L("No cards due"), height: cappedChartHeight)
            } else if days.count > 1 {
                chart(days)
            }

            if futureDue.haveBacklog {
                Toggle(L("Include Backlog"), isOn: $includeBacklog)
                    .amgiFont(.caption)
            }

            ChartFooter(items: [
                (L("Total"), total.formatted()),
                (L("Avg/day"), days.dailyAverage(of: total)),
                (L("Tomorrow"), (futureDue.futureDue[1] ?? 0).formatted()),
                (L("Daily Load"), futureDue.dailyLoad.formatted()),
            ])
        }
    }

    private func chart(_ days: ClosedRange<Int>) -> some View {
        // Overdue days and coming days are two areas, which meet at today.
        let coming = DayBins(max(0, days.lowerBound)...days.upperBound, anchoredAtEnd: false)
        let overdue = days.lowerBound < 0 ? DayBins(days.lowerBound...(-1), anchoredAtEnd: true).bins : []
        let first = overdue.first?.middle ?? coming.domain.lowerBound
        return Chart {
            marks(overdue, name: L("Overdue"), color: palette.fill(.danger))
            marks(coming.bins, name: L("Due"), color: palette.fill(.info))
            if coming.size == 1, days.contains(1) {
                PointMark(x: .value(L("Day"), 1), y: .value(L("Cards"), futureDue.futureDue[1] ?? 0))
                    .foregroundStyle(palette.fill(.accent))
                    .symbolSize(90)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: first...max(first + 1, coming.domain.upperBound))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel(collisionResolution: .greedy)
            }
        }
        .frame(height: cappedChartHeight)
    }

    private func marks(_ bins: [DayBins.Bin], name: String, color: Color) -> some ChartContent {
        ForEach(bins) { bin in
            let perDay = bin.average { futureDue.futureDue[$0] ?? 0 }
            AreaMark(
                x: .value(L("Day"), bin.middle), y: .value(L("Cards"), perDay), series: .value(L("Type"), name)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(LinearGradient(colors: [color.opacity(0.5), color.opacity(0.08)], startPoint: .top, endPoint: .bottom))
            .accessibilityHidden(true)
            LineMark(
                x: .value(L("Day"), bin.middle), y: .value(L("Cards"), perDay), series: .value(L("Type"), name)
            )
            .interpolationMethod(.monotone)
            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            .foregroundStyle(color)
            .accessibilityLabel(bin.days.upperBound < 0 ? L("\(bin.spoken), overdue") : bin.spoken)
            .accessibilityValue(ChartSpeech.count(Int(perDay.rounded()), .card))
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
