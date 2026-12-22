//
//  DeckColorStrip.swift
//  UI
//

import SwiftUI
import Theme

/// The deck's colour at the start of its row. Nothing in a theme that leaves
/// decks plain.
struct DeckColorStrip: View {
    let index: Int

    @Environment(\.palette) private var palette

    var body: some View {
        if let color = palette.deckColor(index) {
            Capsule()
                .fill(color)
                .frame(width: 6)
                .accessibilityHidden(true)
        }
    }
}
