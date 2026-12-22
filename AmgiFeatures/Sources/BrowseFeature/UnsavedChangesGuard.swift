//
//  UnsavedChangesGuard.swift
//  BrowseFeature
//

import SwiftUI
import Theme

extension View {
    /// Asks before leaving an editor that has unsaved changes, for both ways
    /// out: the navigation back button and swiping a sheet down.
    func confirmsDiscardingChanges(_ hasChanges: Bool) -> some View {
        modifier(UnsavedChangesGuard(hasChanges: hasChanges))
    }
}

private struct UnsavedChangesGuard: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false

    let hasChanges: Bool

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasChanges)
            .navigationBarBackButtonHidden(hasChanges)
            .toolbar {
                if hasChanges {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Cancel")) { isConfirming = true }
                            .confirmationDialog(
                                L("Discard changes?"),
                                isPresented: $isConfirming,
                                titleVisibility: .visible
                            ) {
                                Button(L("Discard"), role: .destructive) { dismiss() }
                                Button(L("Cancel"), role: .cancel) {}
                            } message: {
                                Text("Unsaved changes will be lost.", bundle: .module)
                            }
                    }
                }
            }
    }
}
