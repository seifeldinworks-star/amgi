//
//  ProgressRing.swift
//  UI
//

public import SwiftUI
import Theme

/// A share drawn as a ring, with whatever belongs in its middle.
public struct ProgressRing<Center: View>: View {
    private let fraction: Double
    private let color: Color
    private let lineWidth: CGFloat
    private let mark: Double?
    private let center: Center

    @Environment(\.palette) private var palette

    /// - Parameter mark: a share to aim for, drawn as a notch in the ring.
    public init(
        fraction: Double, color: Color, lineWidth: CGFloat = 10, mark: Double? = nil,
        @ViewBuilder center: () -> Center = { EmptyView() }
    ) {
        self.fraction = min(1, max(0, fraction))
        self.color = color
        self.lineWidth = lineWidth
        self.mark = mark
        self.center = center()
    }

    public var body: some View {
        ZStack {
            Circle().stroke(palette.separator, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(AmgiMotion.standard, value: fraction)
            if let mark {
                Circle()
                    .trim(from: max(0, mark - 0.006), to: min(1, mark + 0.006))
                    .stroke(palette.textPrimary, lineWidth: lineWidth + 4)
                    .rotationEffect(.degrees(-90))
            }
            center
        }
        .padding(lineWidth / 2)
    }
}
