//
//  DeleteDeckMessage.swift
//  UI
//

import SwiftUI

/// What deleting a deck does to its cards. A filtered deck only borrows them.
struct DeleteDeckMessage: View {
    let isFiltered: Bool

    var body: some View {
        if isFiltered {
            Text("Only this deck is deleted. Its cards go back to their own decks and keep their progress.", bundle: .module)
        } else {
            Text("This will permanently delete the deck and all its cards.", bundle: .module)
        }
    }
}
