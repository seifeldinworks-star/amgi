//
//  RetrievabilityChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 28.04.2026.
//

public import SwiftUI
import Theme
import UI
public import AnkiKit

/// A hundred dots for all started cards, coloured by the chance of knowing them
/// right now.
public struct RetrievabilityChart: View {
    let retrievability: RetrievabilityBuckets

    public init(retrievability: RetrievabilityBuckets) {
        self.retrievability = retrievability
    }

    @Environment(\.palette) private var palette

    /// The bands, the best known first, by the lowest percent of each.
    static let bands = [90, 70, 50, 0]
    static let dots = 100

    var counts: [Int] {
        Self.bands.map { floor in
            let above = Self.bands.last { $0 > floor } ?? .max
            return retrievability.retrievability.reduce(0) { $1.key >= floor && $1.key < above ? $0 + $1.value : $0 }
        }
    }

    /// The dots of each band: together always a hundred, whatever is rounded.
    static func dots(for counts: [Int]) -> [Int] {
        let total = counts.reduce(0, +)
        guard total > 0 else { return counts.map { _ in 0 } }
        let exact = counts.map { Double($0) * Double(dots) / Double(total) }
        var whole = exact.map { Int($0) }
        let byRest = exact.indices.sorted { exact[$0] - Double(whole[$0]) > exact[$1] - Double(whole[$1]) }
        for index in byRest.prefix(dots - whole.reduce(0, +)) { whole[index] += 1 }
        return whole
    }

    private var colors: [Color] {
        [palette.fill(.positive), palette.fill(.info), palette.fill(.warning), palette.fill(.danger)]
    }

    private var names: [String] {
        [L("Known"), L("Probably known"), L("Fading"), L("Mostly forgotten")]
    }

    public var body: some View {
        let counts = counts, total = counts.reduce(0, +)
        ChartCard(
            title: L("What You Know Right Now"), icon: .brain,
            subtitle: total > 0
                ? L("If all your \(total) started cards came up now, you would know about \(Int(retrievability.sumByCard.rounded())).")
                : nil
        ) {
            if total == 0 {
                ChartPlaceholder(text: L("No retrievability data yet"))
            } else {
                grid(Self.dots(for: counts))
                    .padding(.vertical, AmgiSpacing.sm)
                    .accessibilityHidden(true)
                ChartLegend(items: counts.indices.map { (colors[$0], names[$0], counts[$0].formatted()) })
            }
        }
    }

    private func grid(_ dots: [Int]) -> some View {
        let colors = dots.indices.flatMap { [Color](repeating: self.colors[$0], count: dots[$0]) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AmgiSpacing.xs), count: 20), spacing: AmgiSpacing.xs) {
            ForEach(colors.indices, id: \.self) { index in
                Circle().fill(colors[index]).aspectRatio(1, contentMode: .fit)
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    RetrievabilityChart(retrievability: .sample)
        .padding()
}
#endif
