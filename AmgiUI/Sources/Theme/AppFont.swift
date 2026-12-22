//
//  AppFont.swift
//  Theme
//
//  Created by Vladimir Gusev on 14.05.2026.
//

public import SwiftUI

/// User-selectable typeface preference. Resolved through `\.appFont`
/// environment, consumed by `AmgiFont` so every `.amgiFont(...)` call
/// site picks up the user's choice. Orthogonal to theme and appearance.
public enum AppFont: String, CaseIterable, Sendable, Codable {
    case rounded  // SF Rounded (default)
    case system   // SF Pro
    case serif    // New York (system serif)

    public var design: Font.Design {
        switch self {
        case .rounded: .rounded
        case .system: .default
        case .serif: .serif
        }
    }
}

private struct AppFontKey: EnvironmentKey {
    static let defaultValue: AppFont = .rounded
}

public extension EnvironmentValues {
    var appFont: AppFont {
        get { self[AppFontKey.self] }
        set { self[AppFontKey.self] = newValue }
    }
}

#if os(iOS)
import UIKit

public extension AppFont {
    /// Screen titles are drawn by UIKit, which doesn't read the environment.
    /// Bars pick this up when they are made.
    @MainActor
    func applyToNavigationBars() {
        func font(_ style: UIFont.TextStyle, _ weight: UIFont.Weight, _ size: CGFloat) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            let design: UIFontDescriptor.SystemDesign = switch self {
            case .rounded: .rounded
            case .system: .default
            case .serif: .serif
            }
            let face = base.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? base
            return UIFontMetrics(forTextStyle: style).scaledFont(for: face)
        }
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: font(.headline, .semibold, 17)]
        bar.largeTitleTextAttributes = [.font: font(.largeTitle, .bold, 34)]
    }
}
#endif
