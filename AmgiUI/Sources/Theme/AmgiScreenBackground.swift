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

/// A form in the theme's colours, its rows included.
public struct AmgiForm<Content: View>: View {
    private let content: Content
    @Environment(\.palette) private var palette

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        Form { Group { content }.listRowBackground(palette.surfaceElevated) }.amgiScreenBackground()
    }
}

/// A list in the theme's colours, its rows included.
public struct AmgiList<Content: View>: View {
    private let content: Content
    @Environment(\.palette) private var palette

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        List { Group { content }.listRowBackground(palette.surfaceElevated) }.amgiScreenBackground()
    }
}
