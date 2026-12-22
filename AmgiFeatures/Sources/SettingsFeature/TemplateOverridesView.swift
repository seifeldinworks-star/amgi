//
//  TemplateOverridesView.swift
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
// MemberImportVisibility: CardRenderEngine.displayName is a ReviewFeature extension.
import ReviewFeature

/// R11 per-template override list: each stored override as
/// "Notetype · Template — engine", swipe-to-delete. Names resolve via
/// `NotetypesClient`; an override whose notetype no longer exists shows its
/// raw key and can still be deleted.
struct TemplateOverridesView: View {
    @Shared(.templateRenderOverrides) private var overridesRaw

    @Environment(\.palette) private var palette

    @State private var model = TemplateOverridesModel()

    // Stays a `List` for `onDelete` — swipe-to-delete is the only way to
    // clear an override, so the design chrome is applied to the List rather
    // than moving these rows into a `SettingsGroup`.
    var body: some View {
        List {
            if entries.isEmpty {
                ContentUnavailableView(
                    L("No Overrides"),
                    systemImage: "rectangle.on.rectangle.slash",
                    description: Text("Set one from the render-mode sheet while reviewing.", bundle: .module)
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(entries, id: \.key) { entry in
                    row(for: entry)
                        .listRowBackground(palette.surfaceElevated)
                }
                .onDelete(perform: delete)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .navigationTitle(L("Template Overrides"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: overridesRaw) { await model.loadNames(for: entries.map(\.key)) }
    }

    private var entries: [(key: String, engine: CardRenderEngine)] {
        TemplateRenderOverrides.entries(in: overridesRaw)
    }

    private func row(for entry: (key: String, engine: CardRenderEngine)) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            SettingsIcon(systemImage: "doc.text")
            Text(model.names[entry.key] ?? entry.key)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
            Spacer(minLength: AmgiSpacing.sm)
            Text(entry.engine.displayName)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func delete(at offsets: IndexSet) {
        let keys = offsets.map { entries[$0].key }
        for key in keys {
            let updated = TemplateRenderOverrides.removing(key: key, in: overridesRaw)
            $overridesRaw.withLock { $0 = updated }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        TemplateOverridesView()
    }
}
#endif
