//
//  DeckConfigModel+Presets.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme

extension DeckConfigModel {
    func selectPreset(_ target: DeckConfig) async {
        isPresetMutating = true
        defer { isPresetMutating = false }
        do {
            try await deckClient.selectDeckPreset(deckId, target, applyToChildren)
            await loadConfig()
        } catch {
            destination = .alert(.presetError(L("Failed to switch preset: \(error.localizedDescription)")))
        }
    }

    /// Returns why the preset could not be created, or nil.
    func createPreset(_ name: String) async -> String? {
        guard let base = loaded?.config else { return nil }
        isPresetMutating = true
        defer { isPresetMutating = false }
        do {
            try await deckClient.createDeckPreset(deckId, base, uniqueName(name), applyToChildren)
            await loadConfig()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Returns why the preset could not be renamed, or nil.
    func renamePreset(to name: String) async -> String? {
        guard var base = loaded?.config else { return nil }
        isPresetMutating = true
        defer { isPresetMutating = false }
        do {
            base.name = name
            // Selecting the preset the deck already has only writes its row.
            // Changes on the screen stay there, still to be saved.
            try await deckClient.selectDeckPreset(deckId, base, false)
            loaded?.config = base
            if let index = loaded?.context.allConfig.firstIndex(where: { $0.config.id == base.id }) {
                loaded?.context.allConfig[index].config = base
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func deletePreset() async {
        guard let current = loaded?.config, let fallback = deleteFallbackPreset else { return }
        isPresetMutating = true
        defer { isPresetMutating = false }
        do {
            try await deckClient.deleteDeckPreset(deckId, current.id, fallback, applyToChildren)
            await loadConfig()
        } catch {
            destination = .alert(.presetError(L("Failed to delete preset: \(error.localizedDescription)")))
        }
    }

    func uniqueName(_ base: String) -> String {
        let existing = Set(presetOptions.map { $0.config.name.lowercased() })
        if !existing.contains(base.lowercased()) { return base }
        var n = 2
        while existing.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    // MARK: - FSRS optimize

    /// The engine forgets the request when it begins with the next preset, so
    /// it is repeated until the work has stopped.
    func cancelOptimize() async {
        while isOptimizingFsrs {
            try? deckClient.stopOptimizing()
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    func optimizeCurrentPreset() async {
        guard let editedConfig else { return }
        isOptimizingFsrs = true
        defer { isOptimizingFsrs = false }

        do {
            let edited = parseFloats(fsrsWeightsText)
            let request = FsrsOptimizeRequest(
                search: effectiveParamSearch(),
                currentWeights: FsrsWeights(edited.isEmpty ? currentWeights(from: options) : edited),
                // The engine reads the saved day in UTC; so does this.
                ignoreRevlogsBefore: Self.day(from: options.ignoreRevlogsBeforeDate, in: .gmt),
                relearningStepsPerDay: Int(relearningStepsInDay(editedConfig.config.relearnSteps)),
                runHealthCheck: fsrsHealthCheck
            )

            let result = try await deckClient.computeFsrsParams(request)
            guard !result.weights.isEmpty else {
                destination = .alert(.fsrsError(
                    title: L("Not enough review history"),
                    message: L("FSRS needs more reviews before it can optimize. Try lowering historical retention or expanding the search.")
                ))
                return
            }
            fsrsWeightsText = formatWeights(result.weights.values)
            if result.healthCheck == .failed {
                destination = .alert(.fsrsError(
                    title: L("FSRS health check failed"),
                    message: L("Review history may be inconsistent. Inspect the parameters before saving.")
                ))
            }
        } catch is CancellationError {
        } catch {
            destination = .alert(.fsrsError(
                title: L("Couldn't optimize FSRS parameters"),
                message: error.localizedDescription
            ))
        }
    }

    func optimizeAllPresets() async {
        guard let request = updateRequest(mode: .computeAllParams) else { return }
        isOptimizingFsrs = true
        defer { isOptimizingFsrs = false }

        do {
            try await deckClient.updateDeckConfigs(request)
            await loadConfig()
        } catch is CancellationError {
        } catch {
            destination = .alert(.fsrsError(
                title: L("Couldn't optimize all presets"),
                message: error.localizedDescription
            ))
        }
    }

    // MARK: - FSRS simulator entry

    func openSimulator(mode: FsrsSimulatorMode) {
        guard let loaded, let editedConfig else { return }
        // A preset that was never optimized is scheduled with the defaults.
        let weights = [
            parseFloats(fsrsWeightsText),
            currentWeights(from: options),
            loaded.context.defaults.map { currentWeights(from: $0.config) } ?? []
        ].first { !$0.isEmpty } ?? []
        let context = FsrsSimulatorContext(
            mode: mode,
            weights: weights,
            desiredRetentionPercent: desiredRetention.value.asPercent,
            historicalRetentionPercent: options.historicalRetention.asPercent,
            newCardsPerDay: newLimit.value,
            reviewsPerDay: mode == .workload ? 9999 : reviewLimit.value,
            maxIntervalDays: options.maximumReviewInterval,
            search: effectiveParamSearch(),
            ignoreNewLimit: newCardsIgnoreReviewLimit,
            suspendLeeches: options.leechAction == .suspend,
            leechThreshold: options.leechThreshold,
            learningStepCount: editedConfig.config.learnSteps.count,
            relearningStepCount: editedConfig.config.relearnSteps.count
        )
        destination = .route(.simulator(context))
    }
}
