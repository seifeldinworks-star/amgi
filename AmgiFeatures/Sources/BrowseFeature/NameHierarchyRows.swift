//
//  NameHierarchyRows.swift
//  BrowseFeature
//

import AnkiKit
import SwiftUI
import Theme

/// List rows for tags or decks, one level at a time. The arrow of a row opens
/// the level below it, and the first row goes back up. A search goes through
/// every level.
struct NameHierarchyRows<Row: View>: View {
    let hierarchy: NameHierarchy
    let search: String
    @Binding var level: String?
    @ViewBuilder let row: (String) -> Row

    @Environment(\.palette) private var palette

    static func names(in hierarchy: NameHierarchy, level: String?, search: String) -> [String] {
        search.isEmpty
            ? hierarchy.children(of: level)
            : hierarchy.all.filter { $0.localizedStandardContains(search) }
    }

    var body: some View {
        if search.isEmpty, let level {
            Button {
                self.level = NameHierarchy.parent(of: level)
            } label: {
                Label(level.replacingOccurrences(of: DeckName.separator, with: " › "), systemImage: "chevron.left")
                    .amgiFont(.captionBold)
                    .lineLimit(2)
                    .truncationMode(.head)
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L("Back"))
            .accessibilityValue(DeckName.last(level))
        }
        ForEach(Self.names(in: hierarchy, level: level, search: search), id: \.self) { name in
            HStack {
                row(name)
                if search.isEmpty, hierarchy.hasChildren(name) {
                    Button {
                        level = name
                    } label: {
                        Image(systemName: "chevron.right")
                            .amgiFont(.captionBold)
                            .foregroundStyle(palette.textSecondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("Open \(DeckName.last(name))"))
                }
            }
            .buttonStyle(.borderless)
        }
    }
}
