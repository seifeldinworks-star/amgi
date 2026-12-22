//
//  RetentionChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import SwiftUI
import Theme
public import AnkiKit

public struct RetentionChart: View {
    let trueRetention: TrueRetentionStats
    let period: StatsPeriod

    /// - Parameter period: The answers the numbers were counted from. Rows
    ///   reaching further back are left out, they would miss answers.
    public init(trueRetention: TrueRetentionStats, period: StatsPeriod) {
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
        ChartCard(title: L("True Retention")) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Text("Period", bundle: .module).amgiFont(.captionBold).foregroundStyle(palette.textSecondary)
                    Text("Young", bundle: .module).amgiFont(.captionBold).foregroundStyle(palette.textSecondary)
                    Text("Mature", bundle: .module).amgiFont(.captionBold).foregroundStyle(palette.textSecondary)
                }
                Divider()
                ForEach(rows) { row in
                    GridRow {
                        Text(row.label).amgiFont(.caption)
                        retentionBadge(row.youngRate)
                        retentionBadge(row.matureRate)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.label)
                    .accessibilityValue(
                        L("Young \(retentionSpeech(row.youngRate)), mature \(retentionSpeech(row.matureRate))")
                    )
                }
            }
        }
    }
}

extension RetentionChart {
    /// Nil without any answer, so a real 0% is not shown as missing data.
    static func rate(passed: Int, failed: Int) -> Double? {
        let total = passed + failed
        return total > 0 ? Double(passed) / Double(total) : nil
    }
}

private extension RetentionChart {
    func retentionBadge(_ rate: Double?) -> some View {
        Text(rate.map { ChartSpeech.percent($0 * 100) } ?? "---")
            .amgiFont(.captionBold)
            .monospacedDigit()
            .foregroundStyle(retentionColor(rate))
    }

    func retentionSpeech(_ rate: Double?) -> String {
        rate.map { ChartSpeech.percent($0 * 100) } ?? L("no data")
    }

    func retentionColor(_ rate: Double?) -> Color {
        guard let rate else { return palette.textSecondary }
        if rate >= 0.9 { return palette.positive }
        if rate >= 0.8 { return palette.warning }
        return palette.danger
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    RetentionChart(trueRetention: .sample, period: .all)
        .padding()
}
#endif
