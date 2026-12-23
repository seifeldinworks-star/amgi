//
//  AmgiIcon.swift
//  UI
//

public import SwiftUI

/// The app's own pictures, in full colour. They read on light and dark
/// surfaces alike, so they are never tinted.
public enum AmgiIcon: String, CaseIterable, Sendable {
    /// Only pictures of the tab bar.
    case library, settings
    case study, stats
    case flame, freeze, star, target, exam, clock
    case brain, curve, shield, forecast, reviews, cards, interval, difficulty, buttons, added
    case preview, ahead, forgotten, leech, tag, bolt
    // Medical systems and subjects.
    case heart, lungs, kidney, stomach, thyroid, uterus, blood, bone, skin, neuron, mind, eye
    case virus, antibody, dna, capsule, microscope, distribution, siren, scalpel, teddy, skull, heartbeat

    /// For the tab bar, which draws an image at its own size.
    public var tabImage: Image { Image("tab-\(rawValue)", bundle: .module) }

    fileprivate var image: Image { Image(rawValue, bundle: .module) }
}

/// One of the app's pictures beside a text, which says what it shows.
public struct AmgiIconView: View {
    private let icon: AmgiIcon
    @ScaledMetric private var size: CGFloat

    public init(_ icon: AmgiIcon, size: CGFloat = 28, relativeTo style: Font.TextStyle = .body) {
        self.icon = icon
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    public var body: some View {
        icon.image
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 60))]) {
        ForEach(AmgiIcon.allCases.filter { $0 != .library && $0 != .settings }, id: \.self) { AmgiIconView($0, size: 48) }
    }
    .padding()
}
#endif
