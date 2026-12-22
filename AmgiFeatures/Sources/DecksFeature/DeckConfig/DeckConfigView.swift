//
//  DeckConfigView.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import UI
import AnkiKit
import AnkiClients
import Dependencies

/// Per-deck study options. The editable state and all load/save plumbing
/// live in `DeckConfigModel`; this Container binds each form section to
/// `$model.field` and translates engine outcomes into `destination`
/// transitions. Each form section lives in `DeckConfigSections.swift` so
/// SwiftUI can diff the section in isolation and `body` stays readable.
/// Modal presentation (alert + sheet) is driven by a single
/// `DeckConfigDestination?`, applied via the `DeckConfigPresentations`
/// modifier. See the Decks preview-decoupling spec.
struct DeckConfigView: View {
    let deckId: DeckID
    let deckName: String
    let onDismiss: () -> Void

    @State private var model: DeckConfigModel

    @Environment(\.palette) private var palette

    init(deckId: DeckID, deckName: String, onDismiss: @escaping () -> Void) {
        self.deckId = deckId
        self.deckName = deckName
        self.onDismiss = onDismiss
        _model = State(wrappedValue: DeckConfigModel(deckId: deckId, deckName: deckName))
    }

    var body: some View {
        formContent
            .navigationTitle(L("Deck Options"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .confirmsDiscardingChanges(model.hasUnsavedChanges, inSheet: true, isBusy: model.isBusy)
            .modifier(DeckConfigPresentations(
                destination: $model.destination,
                currentAlert: model.currentAlert,
                alertTitle: model.alertTitle,
                currentPresetName: model.currentPresetName,
                fallbackPresetName: model.deleteFallbackPresetName,
                onCreate: model.createPreset,
                onRename: model.renamePreset,
                onDelete: { Task { await model.deletePreset() } },
                onDiscard: discard
            ))
            // Also runs on the way back from the simulator, which must not
            // lose what was changed before.
            .task { if !model.hasLoadedConfig { await model.loadConfig() } }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button(L("Save")) { Task { if await model.saveConfig() { onDismiss() } } }
                .disabled(!model.hasLoadedConfig || model.isBusy)
        }
    }

    @ViewBuilder
    private var formContent: some View {
        Form {
            if model.isLoading {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else if let loadError = model.loadError {
                Section {
                    Text(loadError).foregroundStyle(palette.danger)
                    Button(L("Retry")) { Task { await model.loadConfig() } }
                }
            } else {
                loadedSections
            }
        }
        .amgiScreenBackground()
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder
    private var loadedSections: some View {
        PresetSection(
            presetOptions: model.presetOptions,
            selectedPresetID: model.selectedPresetID,
            selectedPresetName: model.currentPresetName ?? "-",
            presetUseCount: model.presetUseCount,
            canDeletePreset: model.canDeletePreset,
            isPresetMutating: model.isPresetMutating,
            hasLoadedConfig: model.hasLoadedConfig,
            onSelect: { target in askOrDiscard(before: .selectPreset(target)) },
            onAdd: { askOrDiscard(before: .addPreset) },
            onRename: { model.destination = .prompt(.renamePreset) },
            onDelete: { model.destination = .alert(.deletePresetConfirm) }
        )
        DailyLimitsSection(
            newLimit: $model.newLimit,
            reviewLimit: $model.reviewLimit,
            newCardsIgnoreReviewLimit: $model.newCardsIgnoreReviewLimit,
            applyAllParentLimits: $model.applyAllParentLimits,
            recommendedReviewLimit: model.recommendedReviewLimit
        )
        NewCardsSection(
            fsrsEnabled: model.fsrsEnabled, learningStepsText: $model.learningStepsText, options: $model.options
        )
        LapsesSection(
            fsrsEnabled: model.fsrsEnabled, relearningStepsText: $model.relearningStepsText, options: $model.options
        )
        OrderSection(options: $model.options)
        BurySection(options: $model.options)
        TimerSection(options: $model.options)
        AutoAdvanceSection(options: $model.options)
        AudioSection(options: $model.options)
        FsrsSection(
            fsrsEnabled: $model.fsrsEnabled,
            desiredRetention: $model.desiredRetention,
            rescheduleCards: $model.rescheduleCards,
            fsrsHealthCheck: $model.fsrsHealthCheck,
            fsrsWeightsText: $model.fsrsWeightsText,
            isOptimizingFsrs: model.isOptimizingFsrs,
            onOptimizeCurrent: { Task { await model.optimizeCurrentPreset() } },
            onCancelOptimize: { Task { await model.cancelOptimize() } },
            onOpenSimulatorReview: { model.openSimulator(mode: .review) },
            onOpenSimulatorWorkload: { model.openSimulator(mode: .workload) },
            onOptimizeAll: { Task { await model.optimizeAllPresets() } }
        )
        AdvancedSection(
            fsrsEnabled: model.fsrsEnabled, options: $model.options, ignoreReviewsBefore: $model.ignoreReviewsBefore
        )
        EasyDaysSection(fsrsEnabled: model.fsrsEnabled, days: $model.easyDays)
        ApplySection(applyToChildren: $model.applyToChildren)
    }

    private func askOrDiscard(before step: DiscardingStep) {
        if model.hasUnsavedChanges {
            model.destination = .alert(.discardChanges(before: step))
        } else {
            discard(before: step)
        }
    }

    private func discard(before step: DiscardingStep) {
        switch step {
        case .selectPreset(let target):
            Task { await model.selectPreset(target) }
        case .addPreset:
            model.destination = .prompt(.createPreset)
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        let config = DeckConfig(
            id: DeckConfigID(1),
            name: "Default",
            config: .init(
                learnSteps: [1, 10],
                relearnSteps: [10],
                newPerDay: 20,
                reviewsPerDay: 200,
                graduatingIntervalGood: 1,
                graduatingIntervalEasy: 4,
                leechThreshold: 8,
                desiredRetention: 0.9,
                historicalRetention: 0.9
            )
        )
        $0.deckClient.getDeckConfig = { _ in config }
        $0.deckClient.fetchDeckConfigContext = { _ in
            DeckConfigsForUpdate(
                allConfig: [DeckConfigsForUpdate.ConfigWithExtra(config: config, useCount: 12)],
                currentDeck: DeckConfigsForUpdate.CurrentDeck(name: "Japanese", configID: config.id),
                defaults: config
            )
        }
    }
    return NavigationStack {
        DeckConfigView(deckId: DeckID(1), deckName: "Japanese", onDismiss: {})
    }
}
#endif
