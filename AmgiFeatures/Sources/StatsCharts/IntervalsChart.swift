//
//  IntervalsChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
import Charts
public import AnkiKit

public struct IntervalsChart: View {
    let intervals: IntervalsBuckets

    public init(intervals: IntervalsBuckets) {
        self.intervals = intervals
    }

    @Environment(\.palette) private var palette

    private struct Bucket: Identifiable {
        let id: String
        let label: String
        let count: Int
        let order: Int
    }

    private var buckets: [Bucket] {
        let bucketDefs: [(label: String, range: ClosedRange<Int>)] = [
            ("1d", 0...1),
            ("2d", 2...2),
            ("3-7d", 3...7),
            ("1-2w", 8...14),
            ("2w-1m", 15...30),
            ("1-3m", 31...90),
            ("3-6m", 91...180),
            ("6-12m", 181...365),
            ("1y+", 366...Int.max),
        ]

        return bucketDefs.enumerated().map { index, def in
            let count = intervals.intervals
                .filter { def.range.contains($0.key) }
                .values
                .reduce(0, +)
            return Bucket(id: def.label, label: def.label, count: count, order: index)
        }
        .filter { $0.count > 0 }
    }

    /// The interval in the middle of all cards.
    var median: Int? { intervals.value(atShare: 0.5) }

    public var body: some View {
        let buckets = buckets
        let most = buckets.map(\.count).max() ?? 1
        ChartCard(
            title: L("Review Intervals"), icon: .interval,
            subtitle: median.map { L("Half of your cards come back after \($0) days or later.") }
        ) {
            if buckets.isEmpty {
                ChartPlaceholder(text: L("No interval data"))
            } else {
                Chart {
                    RuleMark(y: .value(L("Cards"), 0))
                        .foregroundStyle(palette.separator)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    ForEach(buckets) { bucket in
                        PointMark(x: .value(L("Interval"), bucket.label), y: .value(L("Cards"), 0))
                            // The area, so that twice the cards look like twice as many.
                            .symbolSize(max(30, 1100 * Double(bucket.count) / Double(most)))
                            .foregroundStyle(
                                bucket.order < 4 ? palette.fill(.info)
                                    : bucket.order < 6 ? palette.fill(.positive) : palette.fill(.mature)
                            )
                            .annotation(position: .top, spacing: AmgiSpacing.xs) {
                                Text(bucket.count.formatted(.number.notation(.compactName)))
                                    .amgiFont(.micro)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .accessibilityLabel(bucket.label)
                            .accessibilityValue(ChartSpeech.count(bucket.count, .card))
                    }
                }
                .chartYScale(domain: -0.6...1)
                .chartYAxis(.hidden)
                .chartXAxis { AxisMarks(values: .automatic) { _ in AxisValueLabel() } }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(height: 110)
            }
        }
    }
}

extension IntervalsBuckets {
    /// The number of days that this share of the cards does not go beyond.
    func value(atShare share: Double) -> Int? {
        let total = intervals.values.reduce(0, +)
        var seen = 0
        for (days, count) in intervals.sorted(by: { $0.key < $1.key }) {
            seen += count
            if Double(seen) >= share * Double(total) { return days }
        }
        return nil
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    IntervalsChart(intervals: .sample)
        .padding()
}
#endif
