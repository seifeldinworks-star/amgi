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

    public init(trueRetention: TrueRetentionStats) {
        self.trueRetention = trueRetention
    }

    @Environment(\.palette) private var palette

    private struct RetentionRow: Identifiable {
        let id: String
        let label: String
        let youngRate: Double?
        let matureRate: Double?
    }

    private var rows: [RetentionRow] {
        func row(_ label: String, _ r: TrueRetentionStats.TrueRetention) -> RetentionRow {
            RetentionRow(
                id: label,
                label: label,
                youngRate: Self.rate(passed: r.youngPassed, failed: r.youngFailed),
                matureRate: Self.rate(passed: r.maturePassed, failed: r.matureFailed)
            )
        }
        return [
            row(L("Today"), trueRetention.today),
            row(L("Yesterday"), trueRetention.yesterday),
            row(L("Week"), trueRetention.week),
            row(L("Month"), trueRetention.month),
            row(L("Year"), trueRetention.year),
            row(L("All Time"), trueRetention.allTime),
        ]
    }

    public var body: some View {
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text("True Retention", bundle: .module).amgiFont(.bodyEmphasis)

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
    RetentionChart(trueRetention: .sample)
        .padding()
}
#endif
