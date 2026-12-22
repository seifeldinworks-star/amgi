//
//  ChartCard.swift
//  StatsCharts
//

public import SwiftUI
import Theme
import UI

/// The card every chart sits on, with its title.
struct ChartCard<Content: View>: View {
    let title: String
    var icon: AmgiIcon?
    /// What the chart shows, in one plain sentence.
    var subtitle: String?
    /// One number for the whole chart, at the end of the title's line.
    var summary: String?
    @ViewBuilder let content: () -> Content

    @Environment(\.palette) private var palette

    var body: some View {
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(
                top: AmgiSpacing.lg, leading: AmgiSpacing.lg, bottom: AmgiSpacing.lg, trailing: AmgiSpacing.lg
            )
        ) {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                HStack(spacing: AmgiSpacing.sm) {
                    if let icon { AmgiIconView(icon) }
                    Text(title).amgiFont(.bodyEmphasis)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    if let summary {
                        Text(summary).amgiFont(.captionBold).foregroundStyle(palette.textSecondary)
                    }
                }
                if let subtitle {
                    Text(subtitle)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content()
            }
        }
    }
}

enum ChartSize {
    static let height: CGFloat = 180
}

/// Stands where the chart would be when there is nothing to draw.
struct ChartPlaceholder: View {
    let text: String
    var height = ChartSize.height

    @Environment(\.palette) private var palette

    var body: some View {
        Text(text)
            .foregroundStyle(palette.textSecondary)
            .frame(maxWidth: .infinity, minHeight: height)
    }
}

/// Numbers under a chart: in a row, or below each other in large text.
public struct ChartFooter: View {
    let items: [(label: String, value: String)]

    public init(items: [(label: String, value: String)]) { self.items = items }

    @Environment(\.palette) private var palette

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.lg) { cells(items) }
            Grid(horizontalSpacing: AmgiSpacing.lg, verticalSpacing: AmgiSpacing.sm) {
                ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { start in
                    GridRow { cells(items[start..<min(start + 2, items.count)]) }
                }
            }
            VStack(spacing: AmgiSpacing.sm) { cells(items) }
        }
    }

    private func cells(_ items: some RandomAccessCollection<(label: String, value: String)>) -> some View {
        ForEach(Array(items), id: \.label) { item in
            VStack(spacing: AmgiSpacing.xxs) {
                Text(item.value).amgiFont(.captionBold).monospacedDigit()
                Text(item.label).amgiFont(.micro).foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// What the colours of a chart stand for, with an optional number each.
struct ChartLegend: View {
    let items: [(color: Color, name: String, value: String?)]

    @Environment(\.palette) private var palette

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 120), spacing: AmgiSpacing.sm)], spacing: AmgiSpacing.xs
        ) {
            ForEach(items, id: \.name) { item in
                HStack(spacing: AmgiSpacing.xs) {
                    Circle().fill(item.color).frame(width: 10, height: 10)
                    Text(item.name).amgiFont(.caption).foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let value = item.value {
                        Text(value).amgiFont(.captionBold).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
