//
//  StudyButton.swift
//  UI
//

import SwiftUI
import Theme

/// The one button that starts studying, the same on Library, Study and a deck.
struct StudyButton: View {
    let title: String
    let isDisabled: Bool
    let onTap: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "play.fill")
                    .accessibilityHidden(true)
                Text(title)
            }
            .amgiFont(size: 16, weight: .semibold, relativeTo: .body)
            .foregroundStyle(isDisabled ? palette.textSecondary : palette.onAccent)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(isDisabled)
    }
}

#if DEBUG
#Preview {
    VStack {
        StudyButton(title: "Study Now", isDisabled: false, onTap: {})
        StudyButton(title: "Nothing due", isDisabled: true, onTap: {})
    }
    .padding()
    .environment(\.palette, .vividLight)
}
#endif
