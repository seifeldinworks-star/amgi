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
}
