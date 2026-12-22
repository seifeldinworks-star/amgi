//
//  SettingsRow.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 05.08.2026.
//

import SwiftUI
import Theme
import UI

// MARK: - Icon

/// A settings row's symbol on a coloured tile, in a fixed 30pt column so titles line up whether
/// the row navigates, toggles, or picks.
struct SettingsIcon: View {
    @Environment(\.palette) private var palette

    let systemImage: String
    var isDestructive = false

    @Environment(\.settingsTint) private var tint

    private var color: Color { isDestructive ? palette.fill(.danger) : palette[keyPath: tint] }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(palette.label(on: color))
            .frame(width: 30, height: 30)
            .background(color, in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// The colour of the symbols in a group of rows.
    @Entry var settingsTint: KeyPath<Palette, Color> & Sendable = \.textSecondary
}

// MARK: - Row

/// One settings row: symbol, title, optional trailing
/// value, chevron. Mirrors `.row` in the design's `styles.css`
/// (44pt minimum height, 17pt title, value in secondary text).
struct SettingsRowLink<Destination: View>: View {
    @Environment(\.palette) private var palette

    let title: String
    let systemImage: String
    var detail: String?
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: AmgiSpacing.md) {
                SettingsIcon(systemImage: systemImage)
                Text(title)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: AmgiSpacing.sm)
                if let detail {
                    Text(detail)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                chevron
            }
            .padding(.horizontal, AmgiSpacing.lg)
            .padding(.vertical, AmgiSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressScale)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(palette.textTertiary)
    }
}

// MARK: - Group chrome

/// The design's `.inset-group`: an elevated panel holding a run of rows.
/// Radius follows the theme's elevation style — the mock's Minimal palette
/// swaps the 14pt shadowed card for a 12pt hairline ring, which is exactly
/// what `palette.elevation == .ring` already means here.
struct SettingsGroup<Content: View>: View {
    @Environment(\.palette) private var palette

    @ViewBuilder let content: () -> Content

    var body: some View {
        AmgiCard(
            background: .surface,
            cornerRadius: palette.elevation == .ring ? AmgiRadius.inset : AmgiRadius.hero,
            contentInsets: EdgeInsets()
        ) {
            VStack(spacing: 0) { content() }
        }
        .padding(.horizontal, AmgiSpacing.lg)
    }
}

/// Hairline between two rows, inset to the symbol's leading edge.
struct SettingsSeparator: View {
    @Environment(\.palette) private var palette

    var body: some View {
        palette.separator
            .frame(height: 0.5)
            .padding(.leading, AmgiSpacing.lg)
    }
}

/// `.section-header` — uppercase, tracked, tertiary. Leading inset lands on
/// the row content (group margin + row padding), not on the screen edge.
struct SettingsSectionHeader: View {
    @Environment(\.palette) private var palette

    let title: String

    var body: some View {
        Text(title)
            .amgiFont(.micro)
            .fontWeight(.semibold)
            .textCase(.uppercase)
            .foregroundStyle(palette.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, AmgiSpacing.xxl)
            .padding(.top, AmgiSpacing.xl)
            .padding(.bottom, AmgiSpacing.sm)
    }
}
