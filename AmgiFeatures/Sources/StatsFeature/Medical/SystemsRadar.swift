//
//  SystemsRadar.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// All organ systems around one centre: how much of each was seen, and how much
/// of that is still known.
struct SystemsRadar: View {
    struct Corner: Equatable {
        let system: MedicalSystem
        let seen: Double
        let known: Double
    }

    let corners: [Corner]

    init(report: StudyReport) {
        corners = MedicalSystem.allCases.compactMap { system in
            guard system.kind == .organ, let tally = report.systems[system]?.tally, tally.cards > 0 else { return nil }
            return Corner(system: system, seen: Double(tally.started) / Double(tally.cards), known: tally.mastery)
        }
    }

    init(corners: [Corner]) { self.corners = corners }

    @Environment(\.palette) private var palette

    /// The share at the edge. A collection that was just begun would be a dot
    /// in the middle of a full scale.
    var edge: Double {
        let most = corners.map(\.seen).max() ?? 0
        return [0.1, 0.25, 0.5].first { most <= $0 } ?? 1
    }

    /// The system that is furthest behind.
    var leastSeen: MedicalSystem? {
        guard corners.contains(where: { $0.seen > 0 }) else { return nil }
        return corners.min { $0.seen < $1.seen }?.system
    }

    var body: some View {
        // Two corners do not make a shape.
        if corners.count >= 3 {
            AmgiCard(cornerRadius: AmgiRadius.inset) {
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    HStack(spacing: AmgiSpacing.sm) {
                        AmgiIconView(.stats)
                        Text("Your Systems at a Glance", bundle: .module)
                            .amgiFont(.bodyEmphasis)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if let leastSeen {
                        Text("You have seen the least of \(leastSeen.title).", bundle: .module)
                    }
                    web.frame(maxWidth: 340).frame(maxWidth: .infinity)
                    HStack(spacing: AmgiSpacing.lg) {
                        legend(L("Seen"), palette.fill(.info))
                        legend(L("Known today"), palette.fill(.positive))
                        Spacer(minLength: 0)
                        Text("Edge: \(edge.formatted(.percent))", bundle: .module)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .amgiFont(.caption)
                }
                .foregroundStyle(palette.textPrimary)
            }
        }
    }

    private var web: some View {
        GeometryReader { place in
            let center = CGPoint(x: place.size.width / 2, y: place.size.height / 2)
            let radius = min(place.size.width, place.size.height) / 2 - 26
            ForEach(1..<5) { ring in
                WebShape(values: corners.map { _ in Double(ring) / 4 })
                    .stroke(palette.separator, lineWidth: ring == 4 ? 2 : 1)
            }
            .padding(26)
            area(corners.map(\.seen), palette.fill(.info))
            area(corners.map(\.known), palette.fill(.positive))
            ForEach(corners.indices, id: \.self) { index in
                let corner = corners[index]
                Image(systemName: corner.system.symbol)
                    .amgiFont(.body)
                    .foregroundStyle(corner.system.color(in: palette))
                    .position(WebShape.point(index, of: corners.count, at: radius + 16, around: center))
                    .accessibilityLabel(corner.system.title)
                    .accessibilityValue(L(
                        "\(corner.seen.formatted(.percent.precision(.fractionLength(0)))) seen, \(corner.known.formatted(.percent.precision(.fractionLength(0)))) known today"
                    ))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func area(_ values: [Double], _ color: Color) -> some View {
        let shape = WebShape(values: values.map { min(1, $0 / edge) })
        return shape.fill(color.opacity(0.3))
            .overlay { shape.stroke(color, style: StrokeStyle(lineWidth: 3, lineJoin: .round)) }
            .padding(26)
            .accessibilityHidden(true)
    }

    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: AmgiSpacing.xs) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(name)
        }
    }
}

/// A closed line through one point per direction, the first one on top.
private struct WebShape: Shape {
    let values: [Double]

    static func point(_ index: Int, of count: Int, at distance: CGFloat, around center: CGPoint) -> CGPoint {
        let angle = 2 * Double.pi * Double(index) / Double(max(1, count)) - .pi / 2
        return CGPoint(x: center.x + distance * cos(angle), y: center.y + distance * sin(angle))
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        return Path { path in
            path.addLines(values.indices.map {
                Self.point($0, of: values.count, at: radius * values[$0], around: center)
            })
            path.closeSubpath()
        }
    }
}

#if DEBUG
#Preview {
    SystemsRadar(corners: MedicalSystem.allCases.filter { $0.kind == .organ }.enumerated().map { index, system in
        .init(system: system, seen: 0.3 + Double(index % 5) * 0.14, known: 0.2 + Double(index % 4) * 0.12)
    })
    .padding()
}
#endif
