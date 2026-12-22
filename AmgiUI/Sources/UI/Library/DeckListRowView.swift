//
//  DeckListRowView.swift
//  UI
//
//  Created by Vladimir Gusev on 14.05.2026.
//

public import SwiftUI
import Theme

public struct DeckListRowView: View {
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
            HStack(spacing: 12) {
                DeckColorStrip(index: data.colorIndex)
                VStack(alignment: .leading, spacing: 2) {
                    Text(data.name)
                        .amgiFont(.body)
                        .bold()
                        .foregroundStyle(palette.textPrimary)
                    Text(metaLine)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                    if data.isFiltered {
                        FilteredDeckLabel()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailingContent
                Image(systemName: "chevron.forward")
                    .amgiFont(.micro)
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // A destructive swipe removes the row before the user can confirm.
            Button { showDeleteAlert = true } label: {
                Label(L("Delete"), systemImage: "trash")
            }
            .tint(palette.danger)
            Button { onRename() } label: {
                Label(L("Rename"), systemImage: "pencil")
            }
            .tint(.orange)
        }
        .alert(L("Delete \"\(data.name)\"?"), isPresented: $showDeleteAlert) {
            Button(L("Delete"), role: .destructive, action: onDelete)
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("This will permanently delete the deck and all its cards.", bundle: .module)
        }
    }

    private var metaLine: String {
        switch (data.totalCount, data.subdeckCount) {
        case (0, _):           return L("Up to date")
        case (let n, 0):       return L("\(n) due")
        case (let n, let s):   return L("\(n) due · \(s) subdecks")
        }
    }

    @ViewBuilder
    private var trailingContent: some View {
        if data.totalCount == 0 {
            Image(systemName: "checkmark")
                .foregroundStyle(palette.textTertiary)
        } else {
            DeckCountBadges(
                newCount: data.newCount,
                learnCount: data.learnCount,
                reviewCount: data.reviewCount
            )
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Due cards row") {
    DeckListRowView(
        data: DeckRowViewData(
            id: 1,
            name: "한국어",
            fullName: "한국어",
            newCount: 20,
            learnCount: 93,
            reviewCount: 74,
            isFiltered: false,
            subdeckCount: 4
        ),
        onTap: {}, onDelete: {}, onRename: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}

#Preview("Up to date row") {
    DeckListRowView(
        data: DeckRowViewData(
            id: 2,
            name: "Español",
            fullName: "Español",
            newCount: 0,
            learnCount: 0,
            reviewCount: 0,
            isFiltered: false,
            subdeckCount: 0
        ),
        onTap: {}, onDelete: {}, onRename: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}

#Preview("Filtered deck row") {
    DeckListRowView(
        data: DeckRowViewData(
            id: 3,
            name: "Hardest cards",
            fullName: "Hardest cards",
            newCount: 0,
            learnCount: 0,
            reviewCount: 24,
            isFiltered: true,
            subdeckCount: 0
        ),
        onTap: {}, onDelete: {}, onRename: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}
#endif
