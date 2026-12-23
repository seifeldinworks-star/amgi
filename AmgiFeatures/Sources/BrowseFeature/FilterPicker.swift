//
//  FilterPicker.swift
//  BrowseFeature
//

package import SwiftUI
import AnkiKit
import Theme
import UI

/// Picks one deck or tag, from a list that may hold thousands.
package struct FilterPicker: View {
    let title: String
    let allTitle: String
    /// Lists every name at once, not one level at a time.
    let isFlat: Bool
    @Binding var selection: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var search = ""
    @State private var level: String?
    @State private var hierarchy: NameHierarchy

    package init(title: String, allTitle: String, names: [String], isFlat: Bool = false, selection: Binding<String?>) {
        self.isFlat = isFlat
        self.title = title
        self.allTitle = allTitle
        _selection = selection
        _hierarchy = State(initialValue: NameHierarchy(names))
        _level = State(initialValue: selection.wrappedValue.flatMap(NameHierarchy.parent(of:)))
    }

    package var body: some View {
        NavigationStack {
            AmgiList {
                if search.isEmpty, isFlat || level == nil { row(nil) }
                if isFlat, search.isEmpty {
                    ForEach(hierarchy.all, id: \.self) { row($0) }
                } else {
                    NameHierarchyRows(hierarchy: hierarchy, search: search, level: $level) { row($0) }
                }
            }
            .overlay {
                if !search.isEmpty,
                   NameHierarchyRows<Text>.names(in: hierarchy, level: nil, search: search).isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
            }
        }
    }

    private func row(_ name: String?) -> some View {
        Button {
            selection = name
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(name.map(DeckName.last) ?? allTitle)
                        .foregroundStyle(palette.textPrimary)
                    if isFlat || !search.isEmpty, let parents = name.flatMap(DeckName.parentPath) {
                        Text(parents)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if name == selection {
                    Image(systemName: "checkmark").foregroundStyle(palette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(name == selection ? .isSelected : [])
    }
}

#if DEBUG
#Preview {
    FilterPicker(
        title: "Tag", allTitle: "All Tags",
        names: ["cardio", "cardio::murmurs", "renal::AKI"], selection: .constant("cardio")
    )
}
#endif
