//
//  CardCountsChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
import Charts
public import AnkiKit

public struct CardCountsChart: View {
    let cardCounts: CardCountsSeries

    public init(cardCounts: CardCountsSeries) {
        self.cardCounts = cardCounts
    }

    @Environment(\.palette) private var palette

    private var chartData: [(name: String, count: Int, color: Color)] {
        let c = cardCounts.excludingInactive
        return [
            (L("New"), Int(c.newCards), palette.cardStateNew),
            (L("Learning"), Int(c.learn), palette.cardStateLearning),
            (L("Relearning"), Int(c.relearn), palette.cardStateRelearn),
            (L("Young"), Int(c.young), palette.cardStateReview),
            (L("Mature"), Int(c.mature), palette.cardStateMature),
            (L("Suspended"), Int(c.suspended), palette.cardStateSuspended),
            (L("Buried"), Int(c.buried), palette.textTertiary),
        ].filter { $0.count > 0 }
    }

    private var total: Int { chartData.reduce(0) { $0 + $1.count } }

    public var body: some View {
        let mature = cardCounts.excludingInactive.mature
        ChartCard(
            title: L("Card Counts"), icon: .cards,
            subtitle: total > 0
                ? L("\(mature) cards are mature: they come back only after three weeks or more.")
                : nil
        ) {
            if chartData.isEmpty {
                ChartPlaceholder(text: L("No cards"))
            } else {
                Chart(chartData, id: \.name) { item in
                    SectorMark(
                        angle: .value(L("Count"), item.count),
                        innerRadius: .ratio(0.68),
                        angularInset: 1.5
                    )
                    .cornerRadius(AmgiRadius.small)
                    .foregroundStyle(item.color)
                    .accessibilityLabel(item.name)
                    .accessibilityValue(ChartSpeech.count(item.count, .card))
                }
                .overlay {
                    VStack(spacing: 0) {
                        Text(total.formatted()).amgiFont(.displayHero, .monospacedDigits)
                        Text("cards", bundle: .module).amgiFont(.caption).foregroundStyle(palette.textSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: 120)
                    .accessibilityHidden(true)
                }
                .frame(height: 200)

                ChartLegend(items: chartData.map { ($0.color, $0.name, $0.count.formatted()) })
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    CardCountsChart(cardCounts: .sample)
        .padding()
}
#endif
