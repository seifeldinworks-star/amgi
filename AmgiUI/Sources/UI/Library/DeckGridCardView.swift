//
//  DeckGridCardView.swift
//  UI
//
//  Created by Vladimir Gusev on 18.09.2026.
//

#if !os(watchOS)
public import SwiftUI
import Theme

public enum DeckLayout: String, CaseIterable, Identifiable, Sendable {
    case list
    case grid

    public var id: String { rawValue }

    var label: String { self == .list ? L("List view") : L("Grid view") }
    var symbol: String { self == .list ? "list.bullet" : "square.grid.2x2" }
}

public struct DeckGridCardView: View {
    let data: DeckRowViewData
    let isSelected: Bool
    let onTap: () -> Void
    let onDelete: () -> Void
    let onRename: () -> Void

    @State private var showDeleteAlert = false
    @Environment(\.palette) private var palette

    public init(
        data: DeckRowViewData,
        isSelected: Bool = false,
        onTap: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onRename: @escaping () -> Void
    ) {
        self.data = data
        self.isSelected = isSelected
        self.onTap = onTap
        self.onDelete = onDelete
        self.onRename = onRename
    }

    public var body: some View {
        Button(action: onTap) {
            AmgiCard(
                background: background,
                cornerRadius: AmgiRadius.hero,
                contentInsets: EdgeInsets(
                    top: AmgiSpacing.md, leading: AmgiSpacing.md,
                    bottom: AmgiSpacing.md, trailing: AmgiSpacing.md
                )
            ) {
                DeckGridCardContent(data: data, pagePalette: palette)
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: AmgiRadius.hero, style: .continuous)
                        .strokeBorder(palette.textPrimary, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(data.name), \(accessibilityCounts)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button { onRename() } label: { Label(L("Rename"), systemImage: "pencil") }
                .tint(palette.textPrimary)
            Button(role: .destructive) { showDeleteAlert = true } label: {
                Label(L("Delete"), systemImage: "trash")
            }
            .tint(palette.danger)
        }
        .alert(L("Delete \"\(data.name)\"?"), isPresented: $showDeleteAlert) {
            Button(L("Delete"), role: .destructive, action: onDelete)
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("This will permanently delete the deck and all its cards.", bundle: .module)
        }
    }

    private var background: AmgiCardBackground {
        palette.deckColor(data.colorIndex).map(AmgiCardBackground.filled) ?? .surface
    }

    private var accessibilityCounts: String {
        guard data.totalCount > 0 else { return L("up to date") }
        var parts: [String] = []
        if data.newCount > 0 { parts.append(L("\(data.newCount) new")) }
        if data.learnCount > 0 { parts.append(L("\(data.learnCount) learning")) }
        if data.reviewCount > 0 { parts.append(L("\(data.reviewCount) to review")) }
        return parts.joined(separator: ", ")
    }
}

private struct DeckGridCardContent: View {
    let data: DeckRowViewData
    /// The palette outside the card, for the pill that sits on it.
    let pagePalette: Palette

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(data.name)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                Text(metaLine)
                    .amgiFont(.micro)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if data.totalCount == 0 {
                Image(systemName: "checkmark.circle.fill")
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
            } else {
                DeckCountBadges(
                    newCount: data.newCount,
                    learnCount: data.learnCount,
                    reviewCount: data.reviewCount
                )
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, AmgiSpacing.md)
                .padding(.vertical, AmgiSpacing.xs)
                .background(pagePalette.surface, in: Capsule())
                .environment(\.palette, pagePalette)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
    }

    private var metaLine: String {
        if data.isFiltered { return L("Filtered deck") }
        if data.totalCount == 0 { return L("Up to date") }
        if data.subdeckCount > 0 { return L("\(data.subdeckCount) subdecks") }
        return data.totalCount == 1 ? L("card due") : L("cards due")
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Grid cards") {
    LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: AmgiSpacing.md)],
        spacing: AmgiSpacing.md
    ) {
        DeckGridCardView(
            data: DeckRowViewData(
                id: 1, name: "한국어", fullName: "한국어",
                newCount: 20, learnCount: 93, reviewCount: 74,
                isFiltered: false, subdeckCount: 4
            ),
            onTap: {}, onDelete: {}, onRename: {}
        )
        DeckGridCardView(
            data: DeckRowViewData(
                id: 2, name: "Español", fullName: "Español",
                newCount: 0, learnCount: 0, reviewCount: 0,
                isFiltered: false, subdeckCount: 0
            ),
            onTap: {}, onDelete: {}, onRename: {}
        )
        DeckGridCardView(
            data: DeckRowViewData(
                id: 3, name: "Hardest cards", fullName: "Hardest cards",
                newCount: 0, learnCount: 0, reviewCount: 24,
                isFiltered: true, subdeckCount: 0
            ),
            onTap: {}, onDelete: {}, onRename: {}
        )
        DeckGridCardView(
            data: DeckRowViewData(
                id: 4, name: "ComputerScience", fullName: "ComputerScience",
                newCount: 20, learnCount: 35, reviewCount: 72,
                isFiltered: false, subdeckCount: 0
            ),
            isSelected: true,
            onTap: {}, onDelete: {}, onRename: {}
        )
    }
    .padding(AmgiSpacing.lg)
    .environment(\.palette, .vividLight)
}
#endif
#endif  // !os(watchOS)
