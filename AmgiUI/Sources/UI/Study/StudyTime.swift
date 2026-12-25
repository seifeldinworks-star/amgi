//
//  StudyTime.swift
//  UI
//

import Foundation
public import SwiftUI
import Theme

/// How long the waiting cards should take.
public struct StudyTimeLabel: View {
    private let minutes: Int

    @Environment(\.palette) private var palette

    public init(minutes: Int) { self.minutes = minutes }

    public var body: some View {
        HStack(spacing: AmgiSpacing.xs) {
            Image(systemName: "clock.fill").accessibilityHidden(true)
            Text(Self.text(minutes)).monospacedDigit()
        }
        .amgiFont(.captionBold)
        .foregroundStyle(palette.textPrimary)
    }

    public static func text(_ minutes: Int) -> String {
        let time = Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return L("about \(time)")
    }

    static func text(rounded minutes: Int) -> String { L("about \(time(rounded: minutes))") }

    /// An estimate over many days does not know the minute.
    static func time(rounded minutes: Int) -> String {
        let rounded = switch minutes {
        case ..<10: minutes
        case ..<120: Int((Double(minutes) / 5).rounded()) * 5
        default: Int((Double(minutes) / 60).rounded()) * 60
        }
        return Duration.seconds(rounded * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
