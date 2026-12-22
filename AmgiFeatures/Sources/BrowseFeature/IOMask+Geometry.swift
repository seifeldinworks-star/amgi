//
//  IOMask+Geometry.swift
//  BrowseFeature
//

#if canImport(UIKit)
import UIKit

// Where a mask is on an image that is drawn in `imgRect`. The canvas passes
// the rect on screen, the workspace the image's own size.

extension IOMask {
    /// A rectangle that is turned around its own origin.
    struct Box {
        let origin: CGPoint
        let size: CGSize
        let angle: CGFloat
    }

    var angle: CGFloat {
        guard let degrees = extras["angle"].flatMap(Double.init) else { return 0 }
        return CGFloat(degrees) * .pi / 180
    }

    /// Nil for a polygon, which has points and no box.
    func box(in imgRect: CGRect) -> Box? {
        func box(_ left: CGFloat, _ top: CGFloat, _ size: CGSize) -> Box {
            Box(origin: absolutePoint(for: CGPoint(x: left, y: top), imgRect: imgRect), size: size, angle: angle)
        }
        switch self {
        case .rect(let left, let top, let width, let height, _):
            return box(left, top, CGSize(width: width * imgRect.width, height: height * imgRect.height))
        case .ellipse(let left, let top, let rx, let ry, _):
            return box(left, top, CGSize(width: rx * 2 * imgRect.width, height: ry * 2 * imgRect.height))
        case .text(let left, let top, let text, let scale, let fontSize, _):
            let font = Self.textFont(scale: scale, fontSize: fontSize, imgRect: imgRect)
            let size = (text as NSString).size(withAttributes: [.font: font])
            return box(left, top, CGSize(width: size.width + 20, height: size.height + 12))
        case .polygon:
            return nil
        }
    }

    static func textFont(scale: CGFloat, fontSize: CGFloat, imgRect: CGRect) -> UIFont {
        let resolvedSize = max(14, imgRect.height * max(fontSize, 0.02) * max(scale, 1))
        return UIFont.systemFont(ofSize: resolvedSize, weight: .semibold)
    }

    /// The smallest upright rectangle around the mask, turned or not.
    func bounds(in imgRect: CGRect) -> CGRect {
        if case .polygon(let points, _) = self {
            return boundingRect(of: points.map { absolutePoint(for: $0, imgRect: imgRect) })
        }
        guard let box = box(in: imgRect) else { return .zero }
        return boundingRect(of: boxCorners(origin: box.origin, size: box.size, angle: box.angle, outset: 0))
    }

    func center(in imgRect: CGRect) -> CGPoint {
        if let box = box(in: imgRect) {
            return transformedPoint(CGPoint(x: box.size.width / 2, y: box.size.height / 2), origin: box.origin, angle: box.angle)
        }
        guard case .polygon(let points, _) = self, !points.isEmpty else { return .zero }
        let center = CGPoint(
            x: points.map(\.x).reduce(0, +) / CGFloat(points.count),
            y: points.map(\.y).reduce(0, +) / CGFloat(points.count)
        )
        return absolutePoint(for: center, imgRect: imgRect)
    }

    /// Moves the mask as far as `delta` while it stays on the image. Nil
    /// without an image, whose zero size would put NaN in the note.
    func moved(by delta: CGPoint, in imgRect: CGRect) -> IOMask? {
        guard imgRect.width > 0, imgRect.height > 0 else { return nil }
        let bounds = bounds(in: imgRect)
        let dx = max(imgRect.minX - bounds.minX, min(imgRect.maxX - bounds.maxX, delta.x)) / imgRect.width
        let dy = max(imgRect.minY - bounds.minY, min(imgRect.maxY - bounds.maxY, delta.y)) / imgRect.height
        switch self {
        case .rect(let left, let top, let width, let height, let extras):
            return .rect(left: left + dx, top: top + dy, width: width, height: height, extras: extras)
        case .ellipse(let left, let top, let rx, let ry, let extras):
            return .ellipse(left: left + dx, top: top + dy, rx: rx, ry: ry, extras: extras)
        case .polygon(let points, let extras):
            return .polygon(points: points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }, extras: extras)
        case .text(let left, let top, let text, let scale, let fontSize, let extras):
            return .text(left: left + dx, top: top + dy, text: text, scale: scale, fontSize: fontSize, extras: extras)
        }
    }
}

func transformedPoint(_ point: CGPoint, origin: CGPoint, angle: CGFloat) -> CGPoint {
    let rotated = rotate(point, by: angle)
    return CGPoint(
        x: origin.x + rotated.x,
        y: origin.y + rotated.y
    )
}

func absolutePoint(for point: CGPoint, imgRect: CGRect) -> CGPoint {
    CGPoint(x: imgRect.minX + point.x * imgRect.width, y: imgRect.minY + point.y * imgRect.height)
}

func normalizedPoint(for point: CGPoint, imgRect: CGRect) -> CGPoint {
    CGPoint(
        x: max(0, min(1, (point.x - imgRect.minX) / imgRect.width)),
        y: max(0, min(1, (point.y - imgRect.minY) / imgRect.height))
    )
}

func boxCorners(origin: CGPoint, size: CGSize, angle: CGFloat, outset: CGFloat) -> [CGPoint] {
    let localCorners = [
        CGPoint(x: -outset, y: -outset),
        CGPoint(x: size.width + outset, y: -outset),
        CGPoint(x: size.width + outset, y: size.height + outset),
        CGPoint(x: -outset, y: size.height + outset)
    ]
    return localCorners.map { transformedPoint($0, origin: origin, angle: angle) }
}

func boundingRect(of points: [CGPoint]) -> CGRect {
    guard let first = points.first else { return .zero }
    var minX = first.x
    var maxX = first.x
    var minY = first.y
    var maxY = first.y
    for point in points.dropFirst() {
        minX = min(minX, point.x)
        maxX = max(maxX, point.x)
        minY = min(minY, point.y)
        maxY = max(maxY, point.y)
    }
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}

func rotate(_ point: CGPoint, by angle: CGFloat) -> CGPoint {
    CGPoint(
        x: point.x * cos(angle) - point.y * sin(angle),
        y: point.x * sin(angle) + point.y * cos(angle)
    )
}

func rotate(_ point: CGPoint, by angle: CGFloat, around pivot: CGPoint) -> CGPoint {
    let translated = CGPoint(
        x: point.x - pivot.x,
        y: point.y - pivot.y
    )
    let rotated = rotate(translated, by: angle)
    return CGPoint(
        x: rotated.x + pivot.x,
        y: rotated.y + pivot.y
    )
}
#endif
