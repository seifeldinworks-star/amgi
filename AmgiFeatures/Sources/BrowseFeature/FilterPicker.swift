//
//  FilterPicker.swift
//  BrowseFeature
//

import SwiftUI
import Theme
import UI

/// Picks one deck or tag to filter by, from a list that may hold thousands.
/// `::` separates levels in both kinds of name.
struct FilterPicker: View {
    let title: String
    let allTitle: String
    let names: [String]
    @Binding var selection: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var search = ""

    private var matches: [String] {
        search.isEmpty ? names : names.filter { $0.localizedStandardContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty { row(nil) }
                ForEach(matches, id: \.self) { row($0) }
            }
            .amgiScreenBackground()
            .overlay {
                if !search.isEmpty, matches.isEmpty { ContentUnavailableView.search(text: search) }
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
        let levels = name?.components(separatedBy: "::") ?? [allTitle]
        return Button {
            selection = name
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(levels.last ?? "")
                        .foregroundStyle(palette.textPrimary)
                    if levels.count > 1 {
                        Text(levels.dropLast().joined(separator: " › "))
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
