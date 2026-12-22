//
//  StudyDeckRow.swift
//  UI
//
//  Created by Vladimir Gusev on 15.05.2026.
//

public import SwiftUI
import Theme

/// A single row in the Study "Up Next" list. Shows a deck tile glyph,
/// the deck name over its parents, and the trailing new/learning/review counts.
public struct StudyDeckRow: View {
    public let data: StudyDeckRowData
    public let onTap: () -> Void

    @Environment(\.palette) private var palette

    public init(data: StudyDeckRowData, onTap: @escaping () -> Void) {
        self.data = data
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                StudyDeckTile(name: data.name, isFiltered: data.isFiltered)
                VStack(alignment: .leading, spacing: 2) {
                    Text(data.name)
                        .amgiFont(.body)
                        .bold()
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if let parentPath = data.parentPath {
                        Text(parentPath)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                    if data.isFiltered {
                        Label(L("Filtered"), systemImage: "bolt.fill")
                            .amgiFont(.caption)
                            .foregroundStyle(palette.customStudyBadge)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DeckCountBadges(
                    newCount: data.newCount,
                    learnCount: data.learnCount,
                    reviewCount: data.reviewCount
                )
            }
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressScale)
    }
}

// MARK: - StudyDeckTile

/// Private tile glyph matching the Library deck tile style.
/// Intentionally duplicated from `DeckListRowView`'s private `DeckTile`
/// to avoid premature abstraction — promote when a third call site appears.
private struct StudyDeckTile: View {
    let name: String
    let isFiltered: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let resolved = DeckTileGlyph.resolve(deckName: name, palette: palette)
        let fill: Color
        let glyphColor: Color
        switch resolved.mode {
        case .emoji:
            fill = palette.surfaceElevated
            glyphColor = palette.textPrimary
        case .letter(let tint):
            fill = tint
            glyphColor = .white
        case .monogram(let tint):
            fill = tint.opacity(0.11)
            glyphColor = tint
        }

        return ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)
                .fill(fill)
                .frame(width: 40, height: 40)
                .overlay(
                    Text(resolved.display)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(glyphColor)
                )
            if isFiltered {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.background)
                    .frame(width: 14, height: 14)
                    .background(palette.customStudyBadge, in: Circle())
                    .offset(x: 4, y: 4)
            }
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Due row") {
    StudyDeckRow(
        data: StudyDeckRowData(
            id: 1,
            name: "한국어 · Vocab Typing",
            newCount: 10,
            learnCount: 8,
            reviewCount: 7,
            isFiltered: false
        ),
        onTap: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}

#Preview("Filtered deck") {
    StudyDeckRow(
        data: StudyDeckRowData(
            id: 2,
            name: "Hard cards only",
            newCount: 0,
            learnCount: 0,
            reviewCount: 24,
            isFiltered: true
        ),
        onTap: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}
#endif
