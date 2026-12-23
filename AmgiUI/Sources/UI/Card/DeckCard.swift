//
//  DeckCard.swift
//  UI
//

import SwiftUI
import Theme

/// A deck as a card in its colour: the name, what waits, and one total. The
/// Library list and the Study tab show the same one.
struct DeckCard: View {
    let data: DeckRowViewData
    /// The parents, e.g. "AnKing › Step 2", where the list shows subdecks.
    var parentPath: String?

    @Environment(\.palette) private var palette

    var body: some View {
        AmgiCard(
            background: palette.deckColor(data.colorIndex).map(AmgiCardBackground.filled) ?? .surface,
            cornerRadius: AmgiRadius.hero,
            contentInsets: EdgeInsets(
                top: AmgiSpacing.md, leading: AmgiSpacing.lg,
                bottom: AmgiSpacing.md, trailing: AmgiSpacing.lg
            )
        ) {
            DeckCardContent(data: data, parentPath: parentPath)
        }
    }
}

private struct DeckCardContent: View {
    let data: DeckRowViewData
    let parentPath: String?

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(data.name)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                if let parentPath {
                    Text(parentPath)
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Text(details)
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if data.totalCount == 0 {
                    Image(systemName: "checkmark.circle.fill")
                } else {
                    Text("\(data.totalCount)")
                        .monospacedDigit()
                        .fixedSize()
                }
            }
            .amgiFont(.sectionHeading)
            .bold()
            .foregroundStyle(palette.textPrimary)
            // The line under the name says it already.
            .accessibilityHidden(true)
        }
    }

    private var details: String {
        let counts = data.totalCount == 0 ? [L("Up to date")] : data.countParts
        return ((data.isFiltered ? [L("Filtered deck")] : []) + counts).joined(separator: " · ")
    }
}
