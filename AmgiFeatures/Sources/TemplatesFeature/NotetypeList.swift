//
//  NotetypeList.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import AnkiKit

/// Plain list of notetypes with swipe actions for rename / delete.
struct NotetypeList: View {
    let entries: [NotetypeNameId]
    let onSelect: (NotetypeNameId) -> Void
    let onRequestDelete: (NotetypeNameId) -> Void
    let onRequestRename: (NotetypeNameId) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        List(entries, id: \.id) { entry in
            NotetypeRow(entry: entry, onTap: { onSelect(entry) })
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { onRequestDelete(entry) } label: {
                        Label(L("Delete"), systemImage: "trash")
                    }
                    Button { onRequestRename(entry) } label: {
                        Label(L("Rename"), systemImage: "pencil")
                    }
                    .tint(palette.accent)
                }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .listStyle(.plain)
    }
}

struct NotetypeRow: View {
    let entry: NotetypeNameId
    let onTap: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "square.stack.3d.up")
                    .foregroundStyle(palette.accent)
                Text(entry.name)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textTertiary)
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}
