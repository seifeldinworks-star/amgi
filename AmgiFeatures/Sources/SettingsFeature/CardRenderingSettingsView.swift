//
//  CardRenderingSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 20.07.2026.
//

import SwiftUI
import AmgiCardWeb
import Theme
import AppCore
import Sharing
import ReviewCore
// MemberImportVisibility: CardRenderEngine is ReviewCore's, but its
// `displayName`/`summary` display helpers are ReviewFeature extensions.
import ReviewFeature

/// R11 "Card Rendering" settings: global engine picker plus a link to the
/// per-template overrides list. Lives under the Review section until the
/// R24 Settings restructure re-homes it.
struct CardRenderingSettingsView: View {
    @Shared(.cardRenderEngine) private var engine

    @Shared(.templateRenderOverrides) private var overridesRaw

    var body: some View {
        SettingsPage {
            // Headerless, like the mock's first group — a "Engine" header
            // above a row also called Engine just says it twice.
            SettingsGroup {
                SettingsPickerRow(
                    title: L("Engine"),
                    systemImage: "cpu",
                    selection: Binding($engine)
                ) {
                    ForEach(CardRenderEngine.allCases, id: \.self) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
            }
            .padding(.top, AmgiSpacing.lg)
            SettingsFootnote(engine.summary)

            SettingsSectionHeader(title: L("Overrides"))
            SettingsGroup {
                SettingsRowLink(
                    title: L("Per-template overrides"),
                    systemImage: "arrow.turn.down.right",
                    detail: L("\(overrideCount) set")
                ) {
                    TemplateOverridesView()
                }
            }
            SettingsFootnote(L("Overrides pick an engine for every card of one template and beat the global choice. Stored on this device only."))
        }
        .navigationTitle(L("Card Rendering"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var overrideCount: Int {
        TemplateRenderOverrides.entries(in: overridesRaw).count
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        CardRenderingSettingsView()
    }
}
#endif
