//
//  IOMask+AnkiText.swift
//  BrowseFeature
//

import Foundation

// How Anki stores masks in the occlusion field of a note. Desktop and other
// devices read the same text, so writing and reading it live side by side.

extension IOMask {
    static func occlusionText(for masks: [IOMask]) -> String {
        zip(masks, ordinals(for: masks))
            .map { $0.occlusionText(ordinal: $1) }
            .joined(separator: "\n")
    }

    func occlusionText(ordinal n: Int) -> String {
        switch self {
        case .rect(let l, let t, let w, let h, let extras):
            return clozeText(
                index: n,
                shape: "rect",
                properties: [("left", f(l)), ("top", f(t)), ("width", f(w)), ("height", f(h))],
                extras: extras,
                reservedKeys: ["left", "top", "width", "height"]
            )
        case .ellipse(let l, let t, let rx, let ry, let extras):
            return clozeText(
                index: n,
                shape: "ellipse",
                properties: [("left", f(l)), ("top", f(t)), ("rx", f(rx)), ("ry", f(ry))],
                extras: extras,
                reservedKeys: ["left", "top", "rx", "ry"]
            )
        case .polygon(let pts, let extras):
            let ptsStr = pts.map { "\(f($0.x)),\(f($0.y))" }.joined(separator: " ")
            return clozeText(
                index: n,
                shape: "polygon",
                properties: [("points", ptsStr)],
                extras: extras,
                reservedKeys: ["points"]
            )
        case .text(let l, let t, let text, let scale, let fontSize, let extras):
            return clozeText(
                index: n,
                shape: "text",
                properties: [("left", f(l)), ("top", f(t)), ("text", text), ("scale", f(scale)), ("fs", f(fontSize))],
                extras: extras,
                reservedKeys: ["left", "top", "text", "scale", "fs"]
            )
        }
    }
}

private extension IOMask {
    func clozeText(
        index: Int,
        shape: String,
        properties: [(String, String)],
        extras: [String: String],
        reservedKeys: Set<String>
    ) -> String {
        let extraTokens = extras.keys.sorted().compactMap { key -> String? in
            guard !reservedKeys.contains(key), let value = extras[key], !value.isEmpty else {
                return nil
            }
            guard !key.hasPrefix(Self.internalKeyPrefix) else {
                return nil
            }
            return "\(key)=\(Self.escaped(value))"
        }
        let allTokens = properties.map { "\($0)=\(Self.escaped($1))" } + extraTokens
        return "{{c\(index)::image-occlusion:\(shape):\(allTokens.joined(separator: ":"))}}"
    }

    /// Anki ends a value at the first unescaped colon.
    static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: ":", with: "\\:")
    }

    func f(_ v: CGFloat) -> String { String(format: "%.3g", v) }
}

/// Parses "{{c1::image-occlusion:rect:left=X:top=Y:width=W:height=H}}" etc. → [IOMask]
///
/// Matches over the whole string, because a text label can contain line breaks.
func parseMasks(from occlusions: String) -> [IOMask] {
    var result: [IOMask] = []
    for match in occlusions.matches(of: /(?s)\{\{c(\d+)::image-occlusion:([a-z]+):(.*?)\}\}(?=\s*(?:\{\{c\d|$))/) {
        let ordinal = Int(match.1)
        let shapeName = String(match.2)
        let stringProps = parseIOProperties(from: String(match.3))
        switch shapeName {
        case "rect":
            if let l = ioCGFloat(stringProps["left"]), let t = ioCGFloat(stringProps["top"]),
               let w = ioCGFloat(stringProps["width"]), let h = ioCGFloat(stringProps["height"]) {
                result.append(
                    .rect(left: l, top: t, width: w, height: h, extras: ioExtras(from: stringProps, excluding: ["left", "top", "width", "height"]))
                        .applyingSerializationOrdinal(ordinal)
                )
            }
        case "ellipse":
            if let l = ioCGFloat(stringProps["left"]), let t = ioCGFloat(stringProps["top"]),
               let rx = ioCGFloat(stringProps["rx"]), let ry = ioCGFloat(stringProps["ry"]) {
                result.append(
                    .ellipse(left: l, top: t, rx: rx, ry: ry, extras: ioExtras(from: stringProps, excluding: ["left", "top", "rx", "ry"]))
                        .applyingSerializationOrdinal(ordinal)
                )
            }
        case "polygon":
            if let raw = stringProps["points"] {
                let coords = raw.components(separatedBy: CharacterSet(charactersIn: ", "))
                    .compactMap { Double($0) }
                var pts: [CGPoint] = []
                pts.reserveCapacity(coords.count / 2)
                var i = 0
                while i + 1 < coords.count {
                    pts.append(CGPoint(x: coords[i], y: coords[i + 1]))
                    i += 2
                }
                if pts.count >= 3 {
                    result.append(
                        .polygon(points: pts, extras: ioExtras(from: stringProps, excluding: ["points"]))
                            .applyingSerializationOrdinal(ordinal)
                    )
                }
            }
        case "text":
            if let l = ioCGFloat(stringProps["left"]),
               let t = ioCGFloat(stringProps["top"]),
               let text = stringProps["text"],
               !text.isEmpty {
                let scale = ioCGFloat(stringProps["scale"]) ?? 1
                let fontSize = ioCGFloat(stringProps["fs"]) ?? 0.055
                result.append(
                    .text(
                        left: l,
                        top: t,
                        text: text,
                        scale: scale,
                        fontSize: fontSize,
                        extras: ioExtras(from: stringProps, excluding: ["left", "top", "text", "scale", "fs"])
                    )
                    .applyingSerializationOrdinal(ordinal)
                )
            }
        default:
            break
        }
    }
    return result
}

func parseIOProperties(from source: String) -> [String: String] {
    // Anchor the key to the `:` token delimiter (or the start of the
    // string). Matching a bare `([A-Za-z]+)=` treated any such sequence
    // *inside a value* as the start of a new property, so a text mask
    // reading "E=mc2" or "y=2x+1" — routine in a science deck — was cut at
    // the `=`, the text was lost, and a bogus property was invented. The
    // corrupted token was then written back into the note and synced.
    guard !source.isEmpty,
          let regex = try? NSRegularExpression(pattern: #"(?:^|(?<!\\):)([A-Za-z]+)="#) else {
        return [:]
    }

    let nsSource = source as NSString
    let matches = regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length))
    guard !matches.isEmpty else { return [:] }

    var properties: [String: String] = [:]
    for (index, match) in matches.enumerated() {
        let key = nsSource.substring(with: match.range(at: 1))
        let valueStart = match.range.location + match.range.length
        // The next match now starts *at* its leading `:` (only the very
        // first match can be `^`-anchored), so the delimiter is already
        // excluded — no -1 here.
        let valueEnd = index + 1 < matches.count ? matches[index + 1].range.location : nsSource.length
        guard valueEnd >= valueStart else { continue }
        let value = nsSource.substring(with: NSRange(location: valueStart, length: valueEnd - valueStart))
        properties[key] = value.replacingOccurrences(of: "\\:", with: ":")
    }
    return properties
}

private func ioCGFloat(_ value: String?) -> CGFloat? {
    guard let value, let numeric = Double(value) else { return nil }
    return CGFloat(numeric)
}

private func ioExtras(from properties: [String: String], excluding keys: Set<String>) -> [String: String] {
    properties.filter { !keys.contains($0.key) }
}
