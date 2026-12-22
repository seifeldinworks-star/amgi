//
//  HourlyChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import SwiftUI
import Theme
import UI
public import AnkiKit
import Foundation

public struct HourlyChart: View {
    let hours: HoursBuckets
    let period: StatsPeriod

    public init(hours: HoursBuckets, period: StatsPeriod) {
        self.hours = hours
        self.period = period
    }

    @Environment(\.palette) private var palette

    private var hourData: [HoursBuckets.Hour] {
        switch period {
        case .day, .week, .month: hours.oneMonth
        case .threeMonths: hours.threeMonths
        case .year: hours.oneYear
        case .all: hours.allTime
        }
    }

    /// An hour needs this many answers before it can be the best one.
    static let answersNeeded = 20

    /// The hour with the highest share of right answers.
    var bestHour: Int? {
        let hours = hourData
        // An hour used once in a while would win or lose by chance.
        let needed = max(Self.answersNeeded, hours.reduce(0) { $0 + $1.total } / 50)
        return hours.indices.filter { hours[$0].total >= needed }.max { share(hours[$0]) < share(hours[$1]) }
    }

    private func share(_ hour: HoursBuckets.Hour) -> Double {
        hour.total > 0 ? Double(hour.correct) / Double(hour.total) : 0
    }

    public var body: some View {
        let hours = hourData, best = bestHour
        ChartCard(
            title: L("Hourly Breakdown"), icon: .clock,
            subtitle: best.map {
                L("You answer best around \(Self.name(of: $0)): \(ChartSpeech.percent(share(hours[$0]) * 100)) right.")
            }
        ) {
            if hours.count != 24 || hours.allSatisfy({ $0.total == 0 }) {
                ChartPlaceholder(text: L("No review data"))
            } else {
                clock(hours, best: best)
                    .frame(maxWidth: 280)
                    .frame(maxWidth: .infinity)
                ChartLegend(items: [
                    (palette.gradeFill(1), L("85% right or more"), nil),
                    (palette.gradeFill(0.8), L("75% to 84%"), nil),
                    (palette.gradeFill(0), L("Below 75%"), nil),
                ])
                Text("The longer a ray, the more you studied in that hour.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func clock(_ hours: [HoursBuckets.Hour], best: Int?) -> some View {
        let most = Double(hours.map(\.total).max() ?? 1)
        return ZStack {
            Circle().fill(palette.separator.opacity(0.35)).padding(AmgiSpacing.xxl)
            ForEach(hours.indices, id: \.self) { hour in
                // By area, as a ray gets wider on its way out.
                Ray(hour: hour, length: (Double(hours[hour].total) / most).squareRoot())
                    .fill(palette.gradeFill(share(hours[hour])))
                    .padding(AmgiSpacing.xxl)
                    .accessibilityElement()
                    .accessibilityLabel(Self.name(of: hour))
                    .accessibilityValue(
                        hours[hour].total > 0
                            ? "\(ChartSpeech.count(hours[hour].total, .review)), \(L("\(ChartSpeech.percent(share(hours[hour]) * 100)) correct"))"
                            : ChartSpeech.count(0, .review)
                    )
            }
            if best != nil {
                AmgiIconView(.star, size: 22).dynamicTypeSize(.large)
            }
            // Midnight on top, as on a clock with 24 hours.
            VStack { hourLabel(0); Spacer(); hourLabel(12) }
            HStack { hourLabel(18); Spacer(); hourLabel(6) }
        }
        .aspectRatio(1, contentMode: .fit)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func hourLabel(_ hour: Int) -> some View {
        Text(Self.name(of: hour))
            .amgiFont(.micro)
            .foregroundStyle(palette.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minWidth: AmgiSpacing.xxl)
            .accessibilityHidden(true)
    }

    static func name(of hour: Int) -> String {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        return (calendar.date(byAdding: .hour, value: hour, to: day) ?? day).formatted(.dateTime.hour())
    }
}

/// One hour of a 24-hour clock, reaching out from around its middle.
private struct Ray: Shape {
    let hour: Int
    var length: Double

    var animatableData: Double {
        get { length }
        set { length = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard length > 0 else { return Path() }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.28
        let middle = Double(hour) * 15 - 90
        let start = Angle.degrees(middle - 6.5), end = Angle.degrees(middle + 6.5)
        return Path {
            $0.addArc(
                center: center, radius: inner + (outer - inner) * max(0.04, length),
                startAngle: start, endAngle: end, clockwise: false
            )
            $0.addArc(center: center, radius: inner, startAngle: end, endAngle: start, clockwise: true)
            $0.closeSubpath()
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    HourlyChart(hours: .sample, period: .month)
        .padding()
}
#endif
