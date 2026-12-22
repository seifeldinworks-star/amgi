//
//  ButtonsChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
import Charts
public import AnkiKit

public struct ButtonsChart: View {
    let buttons: ButtonsBuckets
    let period: StatsPeriod

    public init(buttons: ButtonsBuckets, period: StatsPeriod) {
        self.buttons = buttons
        self.period = period
    }

    @Environment(\.palette) private var palette

    private var buttonCounts: ButtonsBuckets.ButtonCounts {
        switch period {
        case .day, .week, .month: buttons.oneMonth
        case .threeMonths: buttons.threeMonths
        case .year: buttons.oneYear
        case .all: buttons.allTime
        }
    }

    private var names: [String] { [L("Again"), L("Hard"), L("Good"), L("Easy")] }

    private var colors: [Color] {
        [palette.fill(.danger), palette.fill(.warning), palette.fill(.positive), palette.fill(.info)]
    }

    public var body: some View {
        let counts = buttonCounts
        let groups = [(L("Learning"), counts.learning), (L("Young"), counts.young), (L("Mature"), counts.mature)]
            .map { (name: $0.0, presses: Array($0.1.prefix(4))) }
        let sums = names.indices.map { button in
            groups.reduce(0) { $0 + ($1.presses.indices.contains(button) ? $1.presses[button] : 0) }
        }
        let total = sums.reduce(0, +)
        let favourite = sums.indices.max { sums[$0] < sums[$1] } ?? 0
        ChartCard(
            title: L("Answer Buttons"), icon: .buttons,
            subtitle: total > 0
                ? L("You press \(names[favourite]) most: \(ChartSpeech.percent(Double(sums[favourite]) / Double(total) * 100)) of the time.")
                : nil
        ) {
            if total == 0 {
                ChartPlaceholder(text: L("No button data"))
            } else {
                HStack(alignment: .top, spacing: AmgiSpacing.md) {
                    ForEach(groups, id: \.name) { ring($0.name, $0.presses) }
                }
                .padding(.vertical, AmgiSpacing.xs)
                ChartLegend(items: names.indices.map { (colors[$0], names[$0], sums[$0].formatted()) })
            }
        }
    }

    private func ring(_ name: String, _ presses: [Int]) -> some View {
        let total = presses.reduce(0, +)
        return VStack(spacing: AmgiSpacing.xs) {
            Chart(presses.indices, id: \.self) { button in
                SectorMark(
                    angle: .value(L("Count"), presses[button]), innerRadius: .ratio(0.66), angularInset: 1
                )
                .foregroundStyle(colors[button])
                .accessibilityLabel("\(name), \(names[button])")
                .accessibilityValue(ChartSpeech.count(presses[button], .press))
            }
            .background { if total == 0 { Circle().stroke(palette.separator, lineWidth: 8).padding(4) } }
            .overlay {
                Text(total > 0 ? ChartSpeech.percent(Double(total - presses[0]) / Double(total) * 100) : "–")
                    .amgiFont(.bodyEmphasis, .monospacedDigits)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(AmgiSpacing.lg)
                    .accessibilityLabel(L("\(name) remembered"))
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 110)
            Text(name).amgiFont(.caption).foregroundStyle(palette.textSecondary).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    ButtonsChart(buttons: .sample, period: .month)
        .padding()
}
#endif
