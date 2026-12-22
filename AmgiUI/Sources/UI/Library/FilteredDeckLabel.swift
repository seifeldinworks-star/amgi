//
//  FilteredDeckLabel.swift
//  UI
//

import SwiftUI
import Theme

/// Marks a filtered (custom study) deck in the Library and Study lists.
struct FilteredDeckLabel: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Label(L("Filtered"), systemImage: "bolt.fill")
            .amgiFont(.caption)
            .foregroundStyle(palette.customStudyBadge)
    }
}
