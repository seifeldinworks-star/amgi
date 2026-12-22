//
//  Confetti.swift
//  ReviewFeature
//

import SwiftUI

/// Paper falling once behind the end-of-session screen. Draws nothing without
/// colours or when the user has asked for less motion.
struct Confetti: View {
    let colors: [Color]

    private static let duration: TimeInterval = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var isOver = false

    var body: some View {
        if !colors.isEmpty, !reduceMotion, !isOver {
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSince(start)
                Canvas { context, size in
                    for piece in 0..<70 { draw(piece, at: time, in: &context, size: size) }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(Self.duration))
                isOver = true
            }
        }
    }

    private func draw(_ piece: Int, at time: TimeInterval, in context: inout GraphicsContext, size: CGSize) {
        // Fixed per piece, spread so evenly that no pattern shows.
        let spread = (Double(piece) * 0.5698).truncatingRemainder(dividingBy: 1)
        let fall = (time - spread * 1.2) / (Self.duration - 1.2)
        guard fall > 0, fall < 1 else { return }
        let sway = sin(time * 3 + Double(piece)) * 14
        let column = (Double(piece) * 0.7549).truncatingRemainder(dividingBy: 1)
        var paper = context
        paper.translateBy(x: column * size.width + sway, y: fall * (size.height + 40) - 20)
        paper.rotate(by: .radians(time * 4 + Double(piece)))
        paper.fill(
            Path(CGRect(x: -5, y: -3, width: 10, height: 6)),
            with: .color(colors[piece % colors.count])
        )
    }
}

/// Sparks that fly out from the middle once.
struct Sparks: View {
    let colors: [Color]

    private static let duration: TimeInterval = 0.9
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var isOver = false

    var body: some View {
        if !colors.isEmpty, !reduceMotion, !isOver {
            TimelineView(.animation) { timeline in
                let progress = timeline.date.timeIntervalSince(start) / Self.duration
                Canvas { context, size in
                    guard progress > 0, progress < 1 else { return }
                    // Fast at first, then slowing down.
                    let flown = 1 - pow(1 - progress, 3)
                    for spark in 0..<28 {
                        let angle = Double(spark) / 28 * 2 * .pi
                        let reach = 0.6 + (Double(spark) * 0.618).truncatingRemainder(dividingBy: 1) * 0.4
                        let radius = 7 * (1 - progress)
                        let center = CGPoint(
                            x: size.width / 2 * (1 + cos(angle) * flown * reach),
                            y: size.height / 2 * (1 + sin(angle) * flown * reach)
                        )
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                            with: .color(colors[spark % colors.count])
                        )
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(Self.duration))
                isOver = true
            }
        }
    }
}
