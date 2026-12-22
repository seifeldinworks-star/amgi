//
//  CelebrationOverlay.swift
//  ReviewFeature
//

import ReviewCore
import SwiftUI
import Theme
import UI

extension View {
    /// Shows what the session celebrates, with its vibration. Small ones pass
    /// at the top and leave the card usable; big ones fill the screen until
    /// they are over or tapped.
    func celebrations(of session: ReviewSession) -> some View {
        modifier(CelebrationLayer(session: session))
    }
}

private struct CelebrationLayer: ViewModifier {
    let session: ReviewSession

    @State private var haptics = CelebrationHaptics()

    func body(content: Content) -> some View {
        let shown = session.celebration
        content
            .overlay {
                ZStack(alignment: .top) {
                    if let shown {
                        if shown.what.isBig {
                            BigCelebration(what: shown.what) { session.endCelebration() }
                                .transition(AmgiMotion.reveal)
                        } else {
                            CelebrationBanner(what: shown.what)
                                .id(shown.id)
                                .transition(AmgiMotion.slide(from: .top))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .animation(AmgiMotion.momentum, value: shown)
            .onChange(of: shown) { _, shown in
                guard let shown else { return }
                haptics.play(shown.what)
                AccessibilityNotification.Announcement(shown.what.title).post()
            }
            .task(id: shown?.id) {
                guard let shown else { return }
                try? await Task.sleep(for: .seconds(shown.what.isBig ? 3.5 : 1.6))
                if !Task.isCancelled { session.endCelebration() }
            }
    }
}

/// A coloured note at the top with sparks around it.
private struct CelebrationBanner: View {
    let what: Celebration

    @Environment(\.palette) private var palette
    @State private var bounces = 0

    var body: some View {
        let color = what.color(in: palette)
        Label(what.title, systemImage: what.symbol)
            .symbolEffect(.bounce, value: bounces)
            .amgiFont(.cardTitle)
            .foregroundStyle(palette.label(on: color))
            .padding(.horizontal, AmgiSpacing.xl)
            .padding(.vertical, AmgiSpacing.md)
            .background(color, in: Capsule())
            .background { Sparks(colors: palette.deckColors).frame(width: 340, height: 220) }
            .padding(.top, AmgiSpacing.xl)
            .allowsHitTesting(false)
            .accessibilityHidden(true)   // announced instead
            .onAppear { bounces += 1 }
    }
}

private struct BigCelebration: View {
    let what: Celebration
    let onEnd: () -> Void

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 120
    @State private var arrived = false

    var body: some View {
        let color = what.color(in: palette)
        VStack(spacing: AmgiSpacing.lg) {
            Image(systemName: what.symbol)
                .font(.system(size: glyphSize))
                .symbolEffect(.bounce, options: .repeat(2), value: arrived)
                .scaleEffect(arrived || AmgiMotion.prefersReducedMotion ? 1 : 0.2)
                .accessibilityHidden(true)
            Text(what.title).amgiFont(.displayHero)
            Text(what.detail).amgiFont(.body)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(palette.label(on: color))
        .padding(AmgiSpacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Confetti(colors: palette.deckColors) }
        .background(color)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: onEnd)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(L("Closes this"))
        .onAppear {
            withAnimation(AmgiMotion.momentum) { arrived = true }
        }
    }
}

extension Celebration {
    var title: String {
        switch self {
        case .combo(let count): L("\(count) in a row!")
        case .streak(let days): L("\(days) day streak!")
        case .goal: L("Daily goal reached!")
        }
    }

    fileprivate var detail: String {
        switch self {
        case .goal(let goal): L("\(goal) cards today. See you tomorrow, or keep going.")
        default: L("You came back every day. Keep it going.")
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .combo: "bolt.fill"
        case .streak: "flame.fill"
        case .goal: "star.fill"
        }
    }

    fileprivate func color(in palette: Palette) -> Color {
        switch self {
        case .combo(let count): palette.comboColor(count)
        case .streak: palette.fill(.warning)
        case .goal: palette.fill(.positive)
        }
    }
}

extension Palette {
    /// Hotter with every ten.
    func comboColor(_ count: Int) -> Color {
        switch count {
        case ..<10: fill(.info)
        case ..<20: fill(.warning)
        case ..<30: fill(.danger)
        default: fill(.mature)
        }
    }
}

/// The run of right answers, next to the progress bar.
struct ComboBadge: View {
    let combo: Int

    @Environment(\.palette) private var palette

    var body: some View {
        if combo >= 3 {
            let color = palette.comboColor(combo)
            HStack(spacing: AmgiSpacing.xxs) {
                Image(systemName: "bolt.fill").symbolEffect(.bounce, value: combo)
                Text(combo, format: .number)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .amgiFont(.captionBold)
            .foregroundStyle(palette.label(on: color))
            .padding(.horizontal, AmgiSpacing.sm)
            .padding(.vertical, AmgiSpacing.xxs)
            .background(color, in: Capsule())
            .transition(AmgiMotion.reveal)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("\(combo) in a row!"))
        }
    }
}
