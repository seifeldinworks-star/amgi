//
//  EaseChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
public import AnkiKit

/// Card ease, or its FSRS counterpart, card difficulty. The engine sends both
/// as whole percents (250 is 250%), with the median as `average`.
public struct EaseChart: View {
    let buckets: EaseBuckets
    let isDifficulty: Bool

    public init(eases: EaseBuckets) {
        buckets = eases
        isDifficulty = false
    }

    public init(difficulty: EaseBuckets) {
        buckets = difficulty
        isDifficulty = true
    }

    @Environment(\.palette) private var palette

    struct Band {
        let name: String
        let count: Int
        let color: Color
    }

    /// Easy first. A high difficulty is hard, a high ease is easy.
    var bands: [Band] {
        let edges = isDifficulty ? (40, 70) : (200, 250)
        func count(_ belongs: (Int) -> Bool) -> Int {
            buckets.eases.reduce(0) { belongs($1.key) ? $0 + $1.value : $0 }
        }
        let low = count { $0 < edges.0 }, middle = count { $0 >= edges.0 && $0 < edges.1 }, high = count { $0 >= edges.1 }
        return [
            Band(name: L("Easy cards"), count: isDifficulty ? low : high, color: palette.fill(.positive)),
            Band(name: L("Medium cards"), count: middle, color: palette.fill(.warning)),
            Band(name: L("Hard cards"), count: isDifficulty ? high : low, color: palette.fill(.danger)),
        ]
    }

    private var total: Int { buckets.eases.values.reduce(0, +) }

    var averageLabel: String {
        total == 0 ? "---" : ChartSpeech.percent(Double(buckets.average))
    }

    public var body: some View {
        let bands = bands
        ChartCard(
            title: isDifficulty ? L("Card Difficulty") : L("Card Ease"), icon: .difficulty,
            subtitle: total > 0 ? L("\(share(bands[2].count)) of your cards are hard for you.") : nil
        ) {
            if total == 0 {
                ChartPlaceholder(text: isDifficulty ? L("No difficulty data") : L("No ease data"))
            } else {
                gauge(bands)
                ChartLegend(items: bands.map { ($0.color, $0.name, $0.count.formatted()) })
            }
        }
    }

    private func share(_ count: Int) -> String {
        ChartSpeech.percent(Double(count) / Double(total) * 100)
    }

    private func gauge(_ bands: [Band]) -> some View {
        let shown = bands.filter { $0.count > 0 }
        return ZStack(alignment: .bottom) {
            ForEach(shown.indices, id: \.self) { index in
                let start = Double(shown.prefix(index).reduce(0) { $0 + $1.count }) / Double(total)
                let end = start + Double(shown[index].count) / Double(total)
                HalfRing()
                    .trim(from: index > 0 ? start + 0.006 : start, to: index < shown.count - 1 ? max(start + 0.006, end - 0.006) : end)
                    .stroke(shown[index].color, lineWidth: 26)
            }
            VStack(spacing: 0) {
                Text(averageLabel).amgiFont(.displayHero, .monospacedDigits)
                Text(isDifficulty ? L("usual difficulty") : L("usual ease"))
                    .amgiFont(.caption).foregroundStyle(palette.textSecondary)
            }
        }
        .aspectRatio(2, contentMode: .fit)
        .padding(.horizontal, 13)
        .padding(.top, 13)
        .frame(maxWidth: 260)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The upper half of a circle, from left to right.
private struct HalfRing: Shape {
    func path(in rect: CGRect) -> Path {
        Path {
            $0.addArc(
                center: CGPoint(x: rect.midX, y: rect.maxY), radius: min(rect.width / 2, rect.height),
                startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false
            )
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    VStack {
        EaseChart(eases: .sample)
        EaseChart(difficulty: EaseBuckets(eases: [10: 4, 35: 20, 52: 60, 77: 30], average: 53))
    }
    .padding()
}
#endif
