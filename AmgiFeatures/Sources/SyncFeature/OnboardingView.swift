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

package struct OnboardingView: View {
    @Environment(\.palette) private var palette
    @Shared(.onboardingCompleted) private var onboardingCompleted
    @Dependency(\.syncCoordinator) private var coordinator
    @State private var showServerSetup = false
    @State private var showSyncChoice = false

    package init() {}

    @ViewBuilder
    package var body: some View {
        if showSyncChoice {
            syncChoice
        } else {
            WelcomeFlowView {
                withAnimation(AmgiMotion.standard) { showSyncChoice = true }
            }
            .transition(AmgiMotion.reveal)
        }
    }

    private var syncChoice: some View {
        VStack(spacing: AmgiSpacing.xxl) {
            Spacer()

            Image(systemName: "rectangle.stack.fill")
                .font(.system(size: 64))
                .foregroundStyle(palette.accent)

            Text("Stay in sync", bundle: .module)
                .amgiFont(.displayHero)
                .foregroundStyle(palette.textPrimary)

            Text("Study offline, or sync with Anki on your Mac or with a sync server.", bundle: .module)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)

            VStack(spacing: AmgiSpacing.md) {
                Button { showServerSetup = true } label: {
                    Label(L("Set Up Sync"), systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(AmgiPrimaryButtonStyle())

                Button {
                    $onboardingCompleted.withLock { $0 = true }
                } label: {
                    Label(L("Use Locally"), systemImage: "iphone")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(AmgiSecondaryButtonStyle())
            }
            .padding(.horizontal, 32)

            Text("You can change this anytime in sync settings", bundle: .module)
                .amgiFont(.micro)
                .foregroundStyle(palette.textTertiary)

            Spacer()
        }
        .background(palette.background)
        .serverSetupSheet(isPresented: $showServerSetup) {
            $onboardingCompleted.withLock { $0 = true }
            Task { await coordinator.startOrSetUp() }
        }
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    OnboardingView()
}
#endif
