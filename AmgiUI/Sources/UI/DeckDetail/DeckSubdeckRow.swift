//
//  DeckSubdeckRow.swift
//  UI
//
//  Created by Vladimir Gusev on 16.05.2026.
//

public import SwiftUI
import Theme

/// Single subdeck row inside `DeckSubdecksCard`. Renders the deck's
/// leaf name, count badges, and a trailing chevron.
/// Tap is routed through the caller-supplied closure — Container layer
/// wires this to a programmatic navigation push so UI stays
/// independent of `NavigationLink(value:)` and AnkiKit's `DeckInfo`.
public struct DeckSubdeckRow: View {
    public let data: DeckSubdeckRowData
    public let showsDivider: Bool
    public let onTap: () -> Void

    @Environment(\.palette) private var palette

    public init(
        data: DeckSubdeckRowData,
        showsDivider: Bool,
        onTap: @escaping () -> Void
    ) {
        self.data = data
        self.showsDivider = showsDivider
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(data.name)
                        .amgiFont(size: 16, weight: .regular)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if data.isFiltered {
                        FilteredDeckLabel()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                DeckCountBadges(
                    newCount: data.newCount,
                    learnCount: data.learnCount,
                    reviewCount: data.reviewCount
                )

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(palette.border)
                    .frame(height: 0.5)
                    .padding(.leading, 12)
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Subdeck row") {
    DeckSubdeckRow(
        data: DeckSubdeckRowData(
            id: 1,
            name: "Vocab Typing",
            fullName: "한국어::Vocab Typing",
            newCount: 20,
            learnCount: 0,
            reviewCount: 5,
            isFiltered: false
        ),
        showsDivider: true,
        onTap: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}

#Preview("Subdeck row — filtered, no new") {
    DeckSubdeckRow(
        data: DeckSubdeckRowData(
            id: 2,
            name: "Cloze Grammar",
            fullName: "한국어::Cloze Grammar",
            newCount: 0,
            learnCount: 4,
            reviewCount: 9,
            isFiltered: true
        ),
        showsDivider: false,
        onTap: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}
#endif
