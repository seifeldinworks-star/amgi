//
//  TodayStatsCard.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import SwiftUI
import Theme
import UI
public import AnkiKit

public struct PeriodStatsCard: View {
    let period: StatsPeriod
    let today: TodayCounts
    let reviews: ReviewCountsAndTimes

    public init(period: StatsPeriod, today: TodayCounts, reviews: ReviewCountsAndTimes) {
        self.period = period
        self.today = today
        self.reviews = reviews
    }

    @Environment(\.palette) private var palette

    private var periodTitle: String {
        switch period {
        case .day: return L("Today")
        case .week: return L("Last 7 Days")
        case .month: return L("Last Month")
        case .threeMonths: return L("Last 3 Months")
        case .year: return L("Last Year")
        case .all: return L("All Time")
        }
    }

    struct Aggregated {
        var total: Int = 0
        var timeMillis: UInt64 = 0
        var learn: Int = 0
        var relearn: Int = 0
        var young: Int = 0
        var mature: Int = 0
    }

    var aggregated: Aggregated {
        var agg = Aggregated()
        let limit = period.days
        for (dayOffset, rev) in reviews.count {
            let day = Int(dayOffset)
            guard day <= 0, abs(day) < limit else { continue }
            agg.total += rev.total
            agg.learn += Int(rev.learn)
            agg.relearn += Int(rev.relearn)
            agg.young += Int(rev.young)
            agg.mature += Int(rev.mature)
        }
        for (dayOffset, t) in reviews.time {
            let day = Int(dayOffset)
            guard day <= 0, abs(day) < limit else { continue }
            agg.timeMillis += UInt64(t.total)
        }
        return agg
    }

    private var todayAccuracy: String {
        guard today.answerCount > 0 else { return "---" }
        let pct = Int(Double(today.correctCount) / Double(today.answerCount) * 100)
        return "\(pct)%"
    }

    private var todayMatureAccuracy: String {
        guard today.matureCount > 0 else { return "---" }
        let pct = Int(Double(today.matureCorrect) / Double(today.matureCount) * 100)
        return "\(pct)%"
    }

    public var body: some View {
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            statsContent
        }
    }

    @ViewBuilder
    private var statsContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: AmgiSpacing.sm) {
                AmgiIconView(.study)
                Text(periodTitle).amgiFont(.bodyEmphasis).accessibilityAddTraits(.isHeader)
            }

            if period == .day {
                HStack(spacing: AmgiSpacing.sm) {
                    statItem(title: L("Reviewed"), value: today.answerCount.formatted(), color: palette.textPrimary)
                    statItem(title: L("Time"), value: formatMillis(UInt64(today.answerMillis)), color: palette.textPrimary)
                    statItem(title: L("Correct"), value: todayAccuracy, color: palette.positive)
                    statItem(title: L("Mature%"), value: todayMatureAccuracy, color: palette.cardStateMature)
                }
                ProportionBar([
                    (palette.cardStateNew, today.learnCount),
                    (palette.cardStateRelearn, today.relearnCount),
                    (palette.cardStateReview, today.reviewCount),
                ])
                HStack(spacing: AmgiSpacing.sm) {
                    statBadge(L("New"), count: today.learnCount, color: palette.cardStateNew)
                    statBadge(L("Relearn"), count: today.relearnCount, color: palette.cardStateRelearn)
                    statBadge(L("Review"), count: today.reviewCount, color: palette.cardStateReview)
                    statBadge(L("Again"), count: today.answerCount - today.correctCount, color: palette.danger)
                }
            } else {
                let agg = aggregated
                HStack(spacing: AmgiSpacing.sm) {
                    statItem(title: L("Reviewed"), value: agg.total.formatted(), color: palette.textPrimary)
                    statItem(title: L("Time"), value: formatMillis(agg.timeMillis), color: palette.textPrimary)
                }
                ProportionBar([
                    (palette.cardStateNew, agg.learn),
                    (palette.cardStateRelearn, agg.relearn),
                    (palette.cardStateReview, agg.young),
                    (palette.cardStateMature, agg.mature),
                ])
                HStack(spacing: AmgiSpacing.sm) {
                    statBadge(L("New"), count: agg.learn, color: palette.cardStateNew)
                    statBadge(L("Relearn"), count: agg.relearn, color: palette.cardStateRelearn)
                    statBadge(L("Young"), count: agg.young, color: palette.cardStateReview)
                    statBadge(L("Mature"), count: agg.mature, color: palette.cardStateMature)
                }
            }
        }
    }
}

private extension PeriodStatsCard {
    func statItem(title: String, value: String, color: Color) -> some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Text(value).amgiFont(.sectionHeading).foregroundStyle(color)
            Text(title).amgiFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    func statBadge(_ title: String, count: Int, color: Color) -> some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Text(count.formatted()).amgiFont(.bodyEmphasis).foregroundStyle(color)
            Text(title).amgiFont(.micro).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(count.formatted())
    }

    func formatMillis(_ ms: UInt64) -> String {
        let seconds = ms / 1000
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}

// MARK: - Preview

#if DEBUG
#Preview("Today") {
    PeriodStatsCard(period: .day, today: .sample, reviews: .sampleYear)
        .padding()
}

#Preview("Last Month") {
    PeriodStatsCard(period: .month, today: .sample, reviews: .sampleYear)
        .padding()
}
#endif
