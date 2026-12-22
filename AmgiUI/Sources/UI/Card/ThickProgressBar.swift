//
//  ThickProgressBar.swift
//  UI
//

public import SwiftUI
import Theme

/// A thick, round progress bar that swells for a moment when it moves on.
public struct ThickProgressBar: View {
    private let fraction: Double
    private let track: Color?
    private let fill: Color?

    @Environment(\.palette) private var palette

    /// `track` and `fill` nil are the theme's own.
    public init(fraction: Double, track: Color? = nil, fill: Color? = nil) {
        self.fraction = min(max(fraction, 0), 1)
        self.track = track
        self.fill = fill
    }

    public var body: some View {
        GeometryReader { bar in
            Capsule()
                .fill(track ?? palette.separator)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(fill ?? palette.fill(.accent))
                        .overlay(alignment: .top) {
                            // The light along its upper edge.
                            Capsule().fill(.white.opacity(0.3))
                                .frame(height: bar.size.height / 4)
                                .padding(.horizontal, bar.size.height / 2)
                                .padding(.top, bar.size.height / 4)
                        }
                        .frame(width: fraction > 0 ? max(bar.size.height, bar.size.width * fraction) : 0)
                        .opacity(fraction > 0 ? 1 : 0)
                }
        }
        .frame(height: 12)
        .phaseAnimator([false, true], trigger: fraction) { bar, swells in
            bar.scaleEffect(y: swells && !AmgiMotion.prefersReducedMotion ? 1.4 : 1)
        } animation: { _ in AmgiMotion.quick }
        .animation(AmgiMotion.standard, value: fraction)
        .accessibilityHidden(true)
    }
}
