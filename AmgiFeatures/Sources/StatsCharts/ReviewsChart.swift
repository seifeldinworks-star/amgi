//
//  ReviewsChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
import Charts
public import AnkiKit

public struct ReviewsChart: View {
    let reviews: ReviewCountsAndTimes
    let period: StatsPeriod

    public init(reviews: ReviewCountsAndTimes, period: StatsPeriod) {
        self.reviews = reviews
        self.period = period
    }

    @Environment(\.palette) private var palette

    private struct Kind {
        let name: String
        let count: (ReviewCountsAndTimes.Reviews) -> Int
        let color: Color
    }

    private struct Entry: Identifiable {
        let id: String
        let bin: DayBins.Bin
        let kind: String
        let perDay: Double
    }

    private var kinds: [Kind] {
        [
            Kind(name: L("Mature"), count: { $0.mature }, color: palette.fill(.mature)),
            Kind(name: L("Young"), count: { $0.young }, color: palette.fill(.positive)),
            Kind(name: L("Learn"), count: { $0.learn }, color: palette.fill(.info)),
            Kind(name: L("Relearn"), count: { $0.relearn }, color: palette.fill(.danger)),
            Kind(name: L("Filtered"), count: { $0.filtered }, color: palette.fill(.warning)),
        ]
    }

    public var body: some View {
        let days = period.pastDays(in: reviews.count.keys)
        let totals = kinds.map { kind in
            reviews.count.reduce(0) { days.contains($1.key) ? $0 + kind.count($1.value) : $0 }
        }
        let total = totals.reduce(0, +)
        let shown = kinds.indices.filter { totals[$0] > 0 }
        ChartCard(
            title: L("Reviews"), icon: .reviews,
            subtitle: total > 0 && days.count > 1
                ? L("You answered \(total) cards, about \(days.dailyAverage(of: total)) a day.") : nil
        ) {
            if total == 0 {
                ChartPlaceholder(text: L("No review data"))
            } else {
                if days.count > 1 {
                    chart(DayBins(days, anchoredAtEnd: true), kinds: shown.map { kinds[$0] })
                } else {
                    ProportionBar(shown.map { (kinds[$0].color, totals[$0]) })
                        .padding(.vertical, AmgiSpacing.sm)
                }
                ChartLegend(items: shown.map { (kinds[$0].color, kinds[$0].name, totals[$0].formatted()) })
            }
        }
    }

    private func chart(_ bins: DayBins, kinds: [Kind]) -> some View {
        Chart(entries(bins, kinds: kinds)) { entry in
            AreaMark(
                x: .value(L("Day"), entry.bin.middle),
                y: .value(L("Reviews"), entry.perDay)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(by: .value(L("Type"), entry.kind))
            .accessibilityLabel("\(entry.kind), \(entry.bin.spoken)")
            .accessibilityValue(ChartSpeech.count(Int(entry.perDay.rounded()), .review))
        }
        .chartForegroundStyleScale(domain: kinds.map(\.name), range: kinds.map(\.color))
        .chartLegend(.hidden)
        .chartXScale(domain: bins.domain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .frame(height: ChartSize.height)
    }

    /// Every kind on every day: an area with gaps would be drawn wrong.
    private func entries(_ bins: DayBins, kinds: [Kind]) -> [Entry] {
        kinds.flatMap { kind in
            bins.bins.map { bin in
                Entry(
                    id: "\(kind.name)-\(bin.id)", bin: bin, kind: kind.name,
                    perDay: bin.average { reviews.count[$0].map(kind.count) ?? 0 }
                )
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    ReviewsChart(reviews: .sampleYear, period: .month)
        .padding()
}
#endif
