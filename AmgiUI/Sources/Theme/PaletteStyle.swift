//
//  PaletteStyle.swift
//  Theme
//
//  Created by Vladimir Gusev on 14.07.2026.
//

/// How a theme draws card elevation: soft drop shadows (default) or a
/// 1px hairline ring in the separator color (the Modern Minimal look —
/// mockup `box-shadow: 0 0 0 1px separator`).
public enum ElevationStyle: String, Codable, Sendable {
    case shadow
    case ring
}
