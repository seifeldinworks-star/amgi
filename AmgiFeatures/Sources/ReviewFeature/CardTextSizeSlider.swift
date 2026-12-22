//
//  CardTextSizeSlider.swift
//  ReviewFeature
//

import AppCore
import Sharing
package import SwiftUI
import Theme

/// Sets the size of the text on every card.
package struct CardTextSizeSlider: View {
    @Shared(.cardTextScale) private var scale
    @Environment(\.palette) private var palette

    package init() {}

    package var body: some View {
        Slider(value: Binding($scale), in: 0.6...2, step: 0.1) {
            Text("Text size", bundle: .module)
        } minimumValueLabel: {
            Image(systemName: "textformat.size.smaller")
        } maximumValueLabel: {
            Image(systemName: "textformat.size.larger")
        }
        .foregroundStyle(palette.textSecondary)
        .accessibilityValue(Text(scale, format: .percent.precision(.fractionLength(0))))
    }
}
