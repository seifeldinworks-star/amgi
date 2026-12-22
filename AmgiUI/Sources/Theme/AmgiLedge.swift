//
//  AmgiLedge.swift
//  Theme
//

public import SwiftUI

public extension View {
    /// The chrome of a card: its fill, its edge, and in a `.ledge` theme the
    /// thicker edge it stands on. `edge` nil draws a darker shade of the fill.
    func amgiCardChrome(fill: Color, edge: Color?, cornerRadius: CGFloat) -> some View {
        modifier(CardChrome(fill: fill, edge: edge, cornerRadius: cornerRadius))
    }
}

enum Ledge {
    static func depth(_ palette: Palette) -> CGFloat { palette.elevation == .ledge ? 4 : 0 }
    static func edge(of fill: Color) -> Color { fill.mix(with: .black, by: 0.2) }
}

private struct CardChrome: ViewModifier {
    @Environment(\.palette) private var palette
    let fill: Color
    let edge: Color?
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let depth = Ledge.depth(palette)
        let edgeColor = edge ?? Ledge.edge(of: fill)
        content
            .background(fill)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(edge ?? .clear, lineWidth: depth > 0 ? 2 : 1)
            }
            .padding(.bottom, depth)
            .background { shape.fill(depth > 0 ? edgeColor : .clear) }
    }
}

/// A button filled with one colour, for labels that bring their own size. In a
/// `.ledge` theme it stands on a darker edge and sinks into it when pressed;
/// elsewhere it dims like every other button. `color` nil is the theme's accent.
public struct AmgiFilledButtonStyle: ButtonStyle {
    private let color: Color?

    public init(_ color: Color? = nil) { self.color = color }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(FilledButtonChrome(color: color, isPressed: configuration.isPressed))
    }
}

/// The app's main button: `AmgiFilledButtonStyle` with the standard text and
/// padding.
public struct AmgiPrimaryButtonStyle: ButtonStyle {
    @Environment(\.controlSize) private var controlSize

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .amgiFont(.bodyEmphasis)
            .padding(.vertical, controlSize == .large ? 14 : controlSize == .small ? 6 : 10)
            .padding(.horizontal, controlSize == .small ? 14 : 20)
            .modifier(FilledButtonChrome(color: nil, isPressed: configuration.isPressed))
    }
}

private struct FilledButtonChrome: ViewModifier {
    let color: Color?
    let isPressed: Bool

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)
        let depth = Ledge.depth(palette)
        let fill = isEnabled ? color ?? palette.fill(.accent) : palette.border
        content
            .foregroundStyle(
                !isEnabled ? palette.textSecondary : color.map(palette.label(on:)) ?? palette.onAccent
            )
            .background(fill, in: shape)
            .offset(y: isPressed ? depth : 0)
            .padding(.bottom, depth)
            .background {
                shape.fill(isEnabled && depth > 0 ? Ledge.edge(of: fill) : .clear).padding(.top, depth)
            }
            .contentShape(shape)
            .amgiPressFeedback(isPressed && depth == 0)
    }
}
