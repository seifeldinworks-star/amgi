//
//  AmgiCard.swift
//  UI
//
//  Created by Vladimir Gusev on 14.05.2026.
//

public import SwiftUI
public import Theme
import Darwin

/// Background fill options for `AmgiCard` (and the variants built on it).
/// Top-level so the type identity doesn't shift with `AmgiCard`'s
/// generic `Content` parameter — Swift treats nested types of generic
/// structs as parameterized.
public enum AmgiCardBackground: Sendable {
    case surface
    case surfaceElevated
    case solid(Color)
}

/// Atomic rounded panel used by every "card" surface in Amgi.
/// Owns background fill, corner radius, hairline edge, and content insets.
/// Higher-level cards compose this primitive — they don't reimplement the chrome.
public struct AmgiCard<Content: View>: View {
    public let background: AmgiCardBackground
    public let cornerRadius: CGFloat
    public let contentInsets: EdgeInsets
    @ViewBuilder public let content: () -> Content

    @Environment(\.palette) private var palette

    public init(
        background: AmgiCardBackground = .surface,
        cornerRadius: CGFloat = AmgiRadius.hero,
        contentInsets: EdgeInsets = EdgeInsets(
            top: AmgiSpacing.cardInset, leading: AmgiSpacing.cardInset,
            bottom: AmgiSpacing.cardInset, trailing: AmgiSpacing.cardInset
        ),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.background = background
        self.cornerRadius = cornerRadius
        self.contentInsets = contentInsets
        self.content = content
    }

    public var body: some View {
        content()
            .padding(contentInsets)
            .background { backgroundView }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 1)
            }
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch background {
        case .surface:
            palette.surface
        case .surfaceElevated:
            palette.surfaceElevated
        case .solid(let color):
            color
        }
    }
}
