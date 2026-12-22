//
//  AmgiScreenBackground.swift
//  Theme
//

public import SwiftUI

extension View {
    /// The theme's page colour behind a list, form or scroll view, in place of
    /// the system's grouped gray.
    public func amgiScreenBackground() -> some View {
        modifier(AmgiScreenBackground())
    }
}

private struct AmgiScreenBackground: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
    }
}
