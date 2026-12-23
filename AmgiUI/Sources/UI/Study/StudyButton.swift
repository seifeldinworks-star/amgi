//
//  StudyButton.swift
//  UI
//

public import SwiftUI
import Theme

/// The one button that starts studying, the same on Library, Study and a deck.
public struct StudyButton: View {
    let title: String
    let isDisabled: Bool
    let onTap: () -> Void

    public init(title: String, isDisabled: Bool, onTap: @escaping () -> Void) {
        self.title = title
        self.isDisabled = isDisabled
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "play.fill")
                    .accessibilityHidden(true)
                Text(title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(AmgiPrimaryButtonStyle())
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
