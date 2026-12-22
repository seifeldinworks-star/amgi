//
//  RetentionChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import SwiftUI
import Theme
import UI
public import AnkiKit

public struct RetentionChart: View {
    let trueRetention: TrueRetentionStats
    let period: StatsPeriod
    let target: Double?

    /// - Parameter period: The answers the numbers were counted from. Rows
    ///   reaching further back are left out, they would miss answers.
    /// - Parameter target: the share the scheduler aims for, where it is known.
    public init(trueRetention: TrueRetentionStats, period: StatsPeriod, target: Double? = nil) {
        self.target = target
        self.trueRetention = trueRetention
        self.period = period
    }

    @Environment(\.palette) private var palette

    private struct RetentionRow: Identifiable {
        let id: String
        let label: String
        let youngRate: Double?
        let matureRate: Double?
    }

    private var rows: [RetentionRow] {
        func row(_ label: String, days: Int, _ r: TrueRetentionStats.TrueRetention) -> RetentionRow? {
            guard days <= period.days else { return nil }
            return RetentionRow(
                id: label,
                label: label,
                youngRate: Self.rate(passed: r.youngPassed, failed: r.youngFailed),
                matureRate: Self.rate(passed: r.maturePassed, failed: r.matureFailed)
            )
        }
        return [
            row(L("Today"), days: 1, trueRetention.today),
            row(L("Yesterday"), days: 2, trueRetention.yesterday),
            row(L("Week"), days: 7, trueRetention.week),
            row(L("Month"), days: 30, trueRetention.month),
            row(L("Year"), days: 365, trueRetention.year),
            row(L("All Time"), days: StatsPeriod.all.days, trueRetention.allTime),
        ].compactMap(\.self)
    }

    public var body: some View {
        ChartCard(title: L("True Retention"), icon: .shield, subtitle: L("How often you remembered a card that came back after a day or more.")) {
            Grid(alignment: .leading, horizontalSpacing: AmgiSpacing.sm, verticalSpacing: AmgiSpacing.md) {
                ForEach(rows) { row in
                    GridRow {
                        Text(row.label).amgiFont(.caption)
                        RetentionTrack(young: row.youngRate, mature: row.matureRate, target: target)
                        number(row.youngRate, palette.positive)
                        number(row.matureRate, palette.cardStateMature)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.label)
                    .accessibilityValue(
                        L("Young \(retentionSpeech(row.youngRate)), mature \(retentionSpeech(row.matureRate))")
                    )
                }
            }
            .padding(.vertical, AmgiSpacing.xs)
            ChartLegend(items: [
                (palette.fill(.positive), L("Young"), nil), (palette.fill(.mature), L("Mature"), nil),
            ] + (target.map { [(palette.textPrimary, L("Your target"), ChartSpeech.percent($0 * 100))] } ?? []))
        }
    }

    private func number(_ rate: Double?, _ color: Color) -> some View {
        Text(rate.map { ChartSpeech.percent($0 * 100) } ?? "---")
            .amgiFont(.captionBold, .monospacedDigits)
            .foregroundStyle(rate == nil ? palette.textSecondary : color)
    }

    private func retentionSpeech(_ rate: Double?) -> String {
        rate.map { ChartSpeech.percent($0 * 100) } ?? L("no data")
    }
}

/// Two dots on a line from half to everything remembered.
private struct RetentionTrack: View {
    let young: Double?
    let mature: Double?
    let target: Double?

    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { place in
            let dot: CGFloat = 14
            let x = { (rate: Double) in dot / 2 + (place.size.width - dot) * min(1, max(0, (rate - 0.5) / 0.5)) }
            let y = place.size.height / 2
            Capsule().fill(palette.separator).frame(height: 4).position(x: place.size.width / 2, y: y)
            if let young, let mature {
                Capsule().fill(palette.textTertiary)
                    .frame(width: abs(x(young) - x(mature)), height: 4)
                    .position(x: (x(young) + x(mature)) / 2, y: y)
            }
            if let target {
                Capsule().fill(palette.textPrimary).frame(width: 2, height: 20).position(x: x(target), y: y)
            }
            if let young {
                Circle().fill(palette.fill(.positive)).frame(width: dot, height: dot).position(x: x(young), y: y)
            }
            if let mature {
                Circle().fill(palette.fill(.mature)).frame(width: dot, height: dot).position(x: x(mature), y: y)
            }
        }
        .frame(height: 20)
        .frame(minWidth: 60)
    }
}

extension RetentionChart {
    /// Nil without any answer, so a real 0% is not shown as missing data.
    static func rate(passed: Int, failed: Int) -> Double? {
        let total = passed + failed
        return total > 0 ? Double(passed) / Double(total) : nil
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    RetentionChart(trueRetention: .sample, period: .all, target: 0.9)
        .padding()
}
#endif
