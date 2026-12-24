//
//  OnboardingView.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 30.03.2026.
//

package import SwiftUI
import Theme
import UI
import AppCore
import Dependencies
import Sharing

/// The first launch: hello, a daily goal, and where the decks come from.
package struct OnboardingView: View {
    @Shared(.onboardingCompleted) private var onboardingCompleted
    @Shared(.dailyGoal) private var dailyGoal
    @Dependency(\.syncCoordinator) private var coordinator
    @Environment(\.palette) private var palette
    @State private var step = Step.welcome
    @State private var showServerSetup = false

    private enum Step: Int, CaseIterable { case welcome, goal, sync }

    package init() {}

    package var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                Group {
                    switch step {
                    case .welcome: welcome
                    case .goal: goal
                    case .sync: sync
                    }
                }
                .padding(.horizontal, AmgiSpacing.xl)
                .padding(.vertical, AmgiSpacing.lg)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            .id(step)
            .transition(AmgiMotion.reveal)
            buttons
        }
        .background(palette.background)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: step)
        .sensoryFeedback(.selection, trigger: dailyGoal)
        .serverSetupSheet(isPresented: $showServerSetup) {
            finish()
            Task { await coordinator.startOrSetUp() }
        }
    }

    // MARK: - Frame

    private var header: some View {
        HStack(spacing: AmgiSpacing.md) {
            Button { go(-1) } label: {
                Image(systemName: "chevron.left")
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L("Back"))
            ThickProgressBar(fraction: Double(step.rawValue + 1) / Double(Step.allCases.count))
                .padding(.trailing, AmgiSpacing.xxl)
        }
        .padding(.horizontal, AmgiSpacing.sm)
        // The first screen has nothing behind it.
        .opacity(step == .welcome ? 0 : 1)
        .accessibilityHidden(step == .welcome)
        .disabled(step == .welcome)
    }

    private var buttons: some View {
        VStack(spacing: AmgiSpacing.md) {
            switch step {
            case .welcome: mainButton(L("Get Started")) { go(1) }
            case .goal: mainButton(L("Continue")) { go(1) }
            case .sync:
                mainButton(L("Set Up Sync")) { showServerSetup = true }
                Button(action: finish) {
                    Text("Start Without Sync", bundle: .module).frame(maxWidth: .infinity)
                }
                .buttonStyle(AmgiSecondaryButtonStyle())
            }
        }
        .controlSize(.large)
        .frame(maxWidth: 560)
        .padding(.horizontal, AmgiSpacing.xl)
        .padding(.vertical, AmgiSpacing.lg)
    }

    private func mainButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(AmgiPrimaryButtonStyle())
    }

    private func go(_ change: Int) {
        guard let next = Step(rawValue: step.rawValue + change) else { return }
        withAnimation(AmgiMotion.standard) { step = next }
    }

    private func finish() { $onboardingCompleted.withLock { $0 = true } }

    // MARK: - Steps

    private var welcome: some View {
        VStack(spacing: AmgiSpacing.xl) {
            WelcomeIcon()
            title(L("Ranvier"), L("Remember everything you learn, a few minutes a day."))
        }
    }

    private var goal: some View {
        VStack(spacing: AmgiSpacing.xl) {
            title(L("Pick a daily goal"), L("You can change it in Settings at any time."))
            VStack(spacing: AmgiSpacing.md) {
                goalRow(20, L("Relaxed"), "leaf.fill", palette.fill(.positive))
                goalRow(50, L("Regular"), "figure.walk", palette.fill(.info))
                goalRow(100, L("Serious"), "bolt.fill", palette.fill(.warning))
                goalRow(200, L("Exam mode"), "flame.fill", palette.fill(.danger))
            }
        }
    }

    private var sync: some View {
        VStack(spacing: AmgiSpacing.xl) {
            Image(systemName: "macbook.and.iphone")
                .font(.system(size: 96))
                .foregroundStyle(palette.fill(.info))
                .accessibilityHidden(true)
            title(
                L("Bring your decks"),
                L("Sync with Anki on your Mac or with a sync server. You can also start now and set it up later.")
            )
        }
    }

    private func title(_ title: String, _ detail: String) -> some View {
        VStack(spacing: AmgiSpacing.md) {
            Text(title).amgiFont(.displayHero).foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(detail).amgiFont(.body).foregroundStyle(palette.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func goalRow(_ cards: Int, _ name: String, _ symbol: String, _ color: Color) -> some View {
        let isChosen = dailyGoal == cards
        let shape = RoundedRectangle(cornerRadius: AmgiRadius.inset, style: .continuous)
        return Button { $dailyGoal.withLock { $0 = cards } } label: {
            HStack(spacing: AmgiSpacing.lg) {
                Image(systemName: symbol)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(color)
                    .symbolEffect(.bounce, value: isChosen)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(name).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                    Text("\(cards) cards a day", bundle: .module)
                        .amgiFont(.caption).foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .amgiFont(.cardTitle)
                    .foregroundStyle(isChosen ? palette.accent : palette.border)
            }
            .padding(AmgiSpacing.lg)
            .background(isChosen ? palette.accentSoft : palette.surface, in: shape)
            .overlay { shape.strokeBorder(isChosen ? palette.accent : palette.border, lineWidth: 2) }
            .contentShape(shape)
        }
        .buttonStyle(.pressScale)
        .animation(AmgiMotion.quick, value: isChosen)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The app icon, dropping in.
private struct WelcomeIcon: View {
    private static let size: CGFloat = 160
    @State private var arrived = false

    var body: some View {
        // The home screen's icon corner, as a share of its side.
        let shape = RoundedRectangle(cornerRadius: Self.size * 0.2237, style: .continuous)
        Image("WelcomeIcon", bundle: .module)
            .resizable()
            .scaledToFit()
            .frame(width: Self.size, height: Self.size)
            .clipShape(shape)
            .amgiChromeShadow(shape, radius: 20, y: 12, opacity: 0.18)
            .opacity(arrived ? 1 : 0)
            .scaleEffect(arrived || AmgiMotion.prefersReducedMotion ? 1 : 0.6)
            .onAppear { withAnimation(AmgiMotion.momentum) { arrived = true } }
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview {
    OnboardingView()
}
#endif
