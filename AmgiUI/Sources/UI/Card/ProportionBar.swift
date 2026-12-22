//
//  ProportionBar.swift
//  UI
//

public import SwiftUI
import Theme

/// Parts of a whole, side by side in one line.
public struct ProportionBar: View {
    private let parts: [(color: Color, count: Int)]

    public init(_ parts: [(color: Color, count: Int)]) {
        self.parts = parts.filter { $0.count > 0 }
    }

    @Environment(\.palette) private var palette

    public var body: some View {
        let total = max(1, parts.reduce(0) { $0 + $1.count })
        GeometryReader { place in
            // Even the smallest part keeps a visible sliver.
            let gaps = CGFloat(max(0, parts.count - 1)) * AmgiSpacing.xxs
            let sliver: CGFloat = 4
            let room = max(0, place.size.width - gaps - sliver * CGFloat(parts.count))
            HStack(spacing: AmgiSpacing.xxs) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    part.color.frame(width: sliver + room * CGFloat(part.count) / CGFloat(total))
                }
            }
        }
        .background(parts.isEmpty ? palette.separator : .clear)
        .clipShape(Capsule())
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}
