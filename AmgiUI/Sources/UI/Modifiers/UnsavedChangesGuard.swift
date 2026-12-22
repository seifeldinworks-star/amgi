//
//  UnsavedChangesGuard.swift
//  UI
//

public import SwiftUI
import Theme

extension View {
    /// Asks before leaving an editor that has unsaved changes, for both ways
    /// out: the button at the top and swiping a sheet down.
    ///
    /// The root of a sheet has no back button, so `inSheet` keeps Cancel there
    /// without changes too. `isBusy` holds the editor open, during a save.
    public func confirmsDiscardingChanges(
        _ hasChanges: Bool, inSheet: Bool = false, isBusy: Bool = false
    ) -> some View {
        modifier(UnsavedChangesGuard(hasChanges: hasChanges, inSheet: inSheet, isBusy: isBusy))
    }
}

private struct UnsavedChangesGuard: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false

    let hasChanges: Bool
    let inSheet: Bool
    let isBusy: Bool

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasChanges || isBusy)
            .navigationBarBackButtonHidden(hasChanges || isBusy)
            .toolbar {
                if hasChanges || inSheet {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Cancel")) {
                            if hasChanges { isConfirming = true } else { dismiss() }
                        }
                        .disabled(isBusy)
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
