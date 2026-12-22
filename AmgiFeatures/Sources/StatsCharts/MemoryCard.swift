//
//  MemoryCard.swift
//  StatsCharts
//

public import SwiftUI
public import Theme
import UI

/// The first thing to know: how much of what comes back is remembered.
public struct MemoryCard: View {
    private let retention: RetentionSummary
    private let target: Double?

    /// - Parameter target: the share the scheduler aims for, where it is known.
    public init(retention: RetentionSummary, target: Double?) {
        self.retention = retention
        self.target = target
    }

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 124

    public var body: some View {
        ChartCard(title: L("Your Memory"), icon: .brain) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AmgiSpacing.lg) {
                    ring
                    words.frame(minWidth: 150, maxWidth: .infinity, alignment: .leading)
                }
                VStack(spacing: AmgiSpacing.md) {
                    ring
                    words.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if retention.all.isJudged {
                HStack(spacing: AmgiSpacing.lg) {
                    part(L("Young"), retention.young, palette.fill(.positive))
                    part(L("Mature"), retention.mature, palette.fill(.mature))
                }
                .padding(.top, AmgiSpacing.xs)
            }
        }
    }

    private var ring: some View {
        let share = retention.all.isJudged ? retention.all.share : nil
        return ProgressRing(
            fraction: share ?? 0, color: share.map(palette.gradeFill) ?? palette.separator, lineWidth: 14, mark: target
        ) {
            VStack(spacing: 0) {
                Text(share.map { ChartSpeech.percent($0 * 100) } ?? "–")
                    .amgiFont(.displayHero, .monospacedDigits)
                    .contentTransition(.numericText())
                Text("remembered", bundle: .module)
                    .amgiFont(.micro)
                    .foregroundStyle(palette.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(AmgiSpacing.lg)
        }
        .frame(width: ringSize, height: ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Remembered"))
        .accessibilityValue(share.map { ChartSpeech.percent($0 * 100) } ?? L("no data"))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(headline).amgiFont(.bodyEmphasis)
            if let targetLine { Text(targetLine).foregroundStyle(palette.textSecondary) }
            if let change = retention.change.map({ Int(($0 * 100).rounded()) }), change != 0 {
                Label(
                    change > 0 ? L("Up \(change) points from before") : L("Down \(-change) points from before"),
                    systemImage: change > 0 ? "arrow.up.right" : "arrow.down.right"
                )
                .foregroundStyle(change > 0 ? palette.positive : palette.danger)
            }
        }
        .amgiFont(.caption)
        .fixedSize(horizontal: false, vertical: true)
    }

    var headline: String {
        guard retention.all.isJudged, let share = retention.all.share else {
            return L("After about \(RetentionSummary.Rate.testsNeeded) cards have come back to you, this shows how many you remember.")
        }
        return switch Int((share * 10).rounded()) {
        case 10: L("You remember almost every card that comes back.")
        case 5...: L("You remember \(Int((share * 10).rounded())) of every 10 cards that come back.")
        default: L("Fewer than half of the cards that come back are remembered.")
        }
    }

    var targetLine: String? {
        guard let target, retention.all.isJudged, let share = retention.all.share else { return nil }
        let aim = ChartSpeech.percent(target * 100)
        let points = Int((share * 100).rounded()) - Int((target * 100).rounded())
        return switch points {
        case ..<(-1): L("\(-points) points below your target of \(aim)")
        case 2...: L("\(points) points above your target of \(aim)")
        default: L("Right at your target of \(aim)")
        }
    }

    private func part(_ name: String, _ rate: RetentionSummary.Rate, _ color: Color) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            ProgressRing(fraction: rate.share ?? 0, color: color, lineWidth: 6)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(rate.share.map { ChartSpeech.percent($0 * 100) } ?? "–").amgiFont(.bodyEmphasis, .monospacedDigits)
                Text(name).amgiFont(.micro).foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension Palette {
    /// From where on a share of remembered cards is good or fair: a card comes
    /// back when 90% should still know it.
    public static let cardSteps = (good: 0.9, fair: 0.8)

    /// The colour for a share of remembered cards.
    public func gradeFill(_ share: Double) -> Color {
        // As shown, so that equal numbers have equal colours.
        let share = (share * 100).rounded() / 100
        return fill(share >= Self.cardSteps.good ? .positive : share >= Self.cardSteps.fair ? .warning : .danger)
    }
}

#if DEBUG
#Preview {
    VStack {
        MemoryCard(retention: RetentionSummary(
            all: .init(passed: 91, tests: 100), young: .init(passed: 43, tests: 50),
            mature: .init(passed: 48, tests: 50), change: 0.02
        ), target: 0.9)
        MemoryCard(retention: RetentionSummary(), target: 0.9)
    }
    .padding()
}
#endif
