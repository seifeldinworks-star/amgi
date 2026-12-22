//
//  DeckConfigModel.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme

/// Owns the per-deck study-options editing surface: the `deckClient`
/// dependency, the loaded config + context, every editable form field, and
/// all load/save/preset/FSRS I/O. The `DeckConfigView` Container binds its
/// sections to `$model.field` and translates engine outcomes into
/// `destination` transitions, so the view itself carries no `@Dependency`.
@Observable
@MainActor
final class DeckConfigModel {
    let deckId: DeckID
    let deckName: String

    // Internal rather than private: the preset/FSRS methods live in
    // DeckConfigModel+Presets.swift now, and `private` is file-scoped.
    @ObservationIgnored @Dependency(\.deckClient) var deckClient

    var loaded: LoadedConfig?
    var isLoading = true
    var isSaving = false
    var loadError: String?
    var destination: DeckConfigDestination?

    /// The preset's options with the changes made on this screen. The loaded
    /// ones stay in `loaded`, so only what the user touches is ever written.
    var options = DeckConfig.Config()
    // Edited as text, and written back into the options only once it says
    // something else: the weights show fewer digits than are stored.
    var learningStepsText = ""
    var relearningStepsText = ""
    var fsrsWeightsText = ""

    // Options that a deck can set for itself.
    var newLimit = ScopedValue(preset: 20)
    var reviewLimit = ScopedValue(preset: 200)
    var desiredRetention: ScopedValue<Float> = ScopedValue(preset: 0.9)

    // Options of the whole collection.
    var newCardsIgnoreReviewLimit = false
    var applyAllParentLimits = false
    var fsrsEnabled = false
    var fsrsHealthCheck = false

    // What this save does. Asked for each time, never stored.
    /// Moves the due dates of cards this save affects.
    var rescheduleCards = false
    var applyToChildren = false

    var isOptimizingFsrs = false

    var isPresetMutating = false

    struct LoadedConfig {
        var config: DeckConfig
        var context: DeckConfigsForUpdate
    }

    init(deckId: DeckID, deckName: String) {
        self.deckId = deckId
        self.deckName = deckName
    }

    // MARK: - Derived presentation values

    var currentAlert: DeckConfigAlert? {
        if case .alert(let a) = destination { return a }
        return nil
    }

    var alertTitle: String {
        switch currentAlert {
        case .saveFailed: L("Couldn't save deck options")
        case .fsrsError(let title, _): title
        case .presetError: L("Couldn't change preset")
        case .deletePresetConfirm: L("Delete \"\(currentPresetName ?? L("this preset"))\"?")
        case .discardChanges: L("Unsaved changes")
        case nil: ""
        }
    }

    var hasLoadedConfig: Bool { loaded != nil }
    var isBusy: Bool { isSaving || isOptimizingFsrs }
    var currentPresetName: String? { loaded?.config.name }
    var deleteFallbackPresetName: String? { deleteFallbackPreset?.name }

    var presetOptions: [DeckConfigsForUpdate.ConfigWithExtra] {
        (loaded?.context.allConfig ?? [])
            .sorted { $0.config.name.localizedCaseInsensitiveCompare($1.config.name) == .orderedAscending }
    }

    var selectedPresetID: DeckConfigID { loaded?.config.id ?? DeckConfigID(0) }

    var canDeletePreset: Bool {
        // Preset id 1 is the built-in Default preset and cannot be removed.
        selectedPresetID.rawValue != 0 && selectedPresetID.rawValue != 1 && presetOptions.count > 1
    }

    var deleteFallbackPreset: DeckConfig? {
        presetOptions.first(where: { $0.config.id.rawValue == 1 && $0.config.id != selectedPresetID })?.config
            ?? presetOptions.first(where: { $0.config.id != selectedPresetID })?.config
    }

    var presetUseCount: Int {
        loaded.flatMap { l in l.context.allConfig.first(where: { $0.config.id == l.config.id })?.useCount } ?? 0
    }

    var defaultParamSearch: String {
        "\(DeckSearch.presetTerm(loaded?.config.name ?? deckName)) -is:suspended"
    }

    // MARK: - Load / save

    func loadConfig() async {
        isLoading = true
        loadError = nil
        do {
            let config = try await deckClient.getDeckConfig(deckId)
            let context = try await deckClient.fetchDeckConfigContext(deckId)
            apply(config: config, context: context)
            isLoading = false
        } catch {
            loadError = L("Failed to load deck options: \(error.localizedDescription)")
            isLoading = false
        }
    }

    func apply(config: DeckConfig, context: DeckConfigsForUpdate) {
        loaded = LoadedConfig(config: config, context: context)
        options = config.config
        learningStepsText = formatSteps(options.learnSteps)
        relearningStepsText = formatSteps(options.relearnSteps)
        fsrsWeightsText = formatWeights(currentWeights(from: options))

        let limits = context.currentDeck?.limits ?? .init()
        newLimit = ScopedValue(
            preset: options.newPerDay,
            deck: limits.new,
            lastToday: limits.newToday,
            isTodayActive: limits.newTodayActive
        )
        reviewLimit = ScopedValue(
            preset: options.reviewsPerDay,
            deck: limits.review,
            lastToday: limits.reviewToday,
            isTodayActive: limits.reviewTodayActive
        )
        desiredRetention = ScopedValue(preset: options.desiredRetention, deck: limits.desiredRetention)

        newCardsIgnoreReviewLimit = context.newCardsIgnoreReviewLimit
        applyAllParentLimits = context.applyAllParentLimits
        fsrsHealthCheck = context.fsrsHealthCheck
        fsrsEnabled = context.fsrs
        rescheduleCards = false
    }

    var hasUnsavedChanges: Bool {
        guard let loaded else { return false }
        return editedConfig != loaded.config
            || editedLimits != (loaded.context.currentDeck?.limits ?? .init()).inEffect
            || newCardsIgnoreReviewLimit != loaded.context.newCardsIgnoreReviewLimit
            || applyAllParentLimits != loaded.context.applyAllParentLimits
            || fsrsHealthCheck != loaded.context.fsrsHealthCheck
            || fsrsEnabled != loaded.context.fsrs
    }

    /// The preset as this screen would save it.
    var editedConfig: DeckConfig? {
        guard var edited = loaded?.config else { return nil }
        edited.config = options
        edited.config.newPerDay = newLimit.preset
        edited.config.reviewsPerDay = reviewLimit.preset
        edited.config.desiredRetention = desiredRetention.preset
        edited.config.learnSteps = steps(in: learningStepsText, replacing: options.learnSteps)
        edited.config.relearnSteps = steps(in: relearningStepsText, replacing: options.relearnSteps)
        if hasEditedWeights {
            // Newer FSRS revisions write to params6; clear the older slots
            // so the backend uses the current generation.
            edited.config.fsrsParams6 = parseFloats(fsrsWeightsText)
            edited.config.fsrsParams5 = []
            edited.config.fsrsParams4 = []
        }
        return edited
    }

    private var hasEditedWeights: Bool {
        fsrsWeightsText != formatWeights(currentWeights(from: options))
    }

    private func steps(in text: String, replacing stored: [Float]) -> [Float] {
        let steps = parseSteps(text)
        return steps == parseSteps(formatSteps(stored)) ? stored : steps
    }

    /// The deck's own limits and retention, as the screen shows them.
    var editedLimits: DeckConfigsForUpdate.CurrentDeck.Limits {
        .init(
            review: reviewLimit.deck,
            new: newLimit.deck,
            reviewToday: reviewLimit.today,
            newToday: newLimit.today,
            reviewTodayActive: reviewLimit.today != nil,
            newTodayActive: newLimit.today != nil,
            desiredRetention: desiredRetention.deck
        )
    }

    /// Reviews before this day don't count for FSRS. Nil when all of them do.
    var ignoreReviewsBefore: Date? {
        get { Self.day(from: options.ignoreRevlogsBeforeDate, in: .current) }
        set { options.ignoreRevlogsBeforeDate = newValue?.formatted(Self.dayFormat(in: .current)) ?? "" }
    }

    /// Monday to Sunday, in the three levels the engine knows.
    var easyDays: [EasyDayLevel] {
        get { storedEasyDays.map(EasyDayLevel.init(share:)) }
        set {
            var stored = storedEasyDays
            for (day, level) in newValue.enumerated() where level != EasyDayLevel(share: stored[day]) {
                stored[day] = level.rawValue
            }
            options.easyDaysPercentages = stored
        }
    }

    private var storedEasyDays: [Float] {
        options.easyDaysPercentages.count == 7 ? options.easyDaysPercentages : Array(repeating: 1, count: 7)
    }

    /// The review limit this many new cards a day call for, when the one set
    /// is lower.
    var recommendedReviewLimit: Int? {
        let recommended = min(9999, newLimit.value * 10)
        return recommended > reviewLimit.value ? recommended : nil
    }

    /// FSRS-4.5, FSRS-5 and FSRS-6 have 17, 19 and 21 weights; empty means the defaults.
    var hasValidWeights: Bool {
        let tokens = fsrsWeightsText.split { $0 == "," || $0.isWhitespace }
        let values = parseFloats(fsrsWeightsText)
        return values.count == tokens.count && [0, 17, 19, 21].contains(values.count)
    }

    func saveConfig() async -> Bool {
        guard let request = updateRequest(mode: applyToChildren ? .applyToChildren : .normal) else { return false }
        isSaving = true
        defer { isSaving = false }

        do {
            try await deckClient.updateDeckConfigs(request)
            return true
        } catch {
            destination = .alert(.saveFailed(error.localizedDescription))
            return false
        }
    }

    /// Everything on the screen, or nil after telling the user what is wrong.
    func updateRequest(mode: UpdateDeckConfigsMode) -> UpdateDeckConfigsRequest? {
        guard let loaded, let editedConfig else { return nil }
        guard hasValidWeights || !hasEditedWeights else {
            destination = .alert(.saveFailed(L("FSRS weights must be 17, 19 or 21 numbers. Leave the field empty to use the defaults.")))
            return nil
        }
        return UpdateDeckConfigsRequest(
            targetDeckID: deckId,
            configs: [editedConfig],
            mode: mode,
            cardStateCustomizer: loaded.context.cardStateCustomizer,
            limits: editedLimits,
            newCardsIgnoreReviewLimit: newCardsIgnoreReviewLimit,
            fsrs: fsrsEnabled,
            applyAllParentLimits: applyAllParentLimits,
            fsrsReschedule: fsrsEnabled && rescheduleCards,
            fsrsHealthCheck: fsrsHealthCheck
        )
    }
}

/// How many reviews the user wants on a weekday.
enum EasyDayLevel: Float {
    case minimum = 0
    case reduced = 0.5
    case normal = 1

    /// Exactly 1 is normal, exactly 0 is minimum, and all between is reduced.
    init(share: Float) {
        self = share == 1 ? .normal : share == 0 ? .minimum : .reduced
    }
}

/// Bound to sliders, which work in `Double`.
extension Float {
    var asDouble: Double {
        get { Double(self) }
        set { self = Float(newValue) }
    }

    /// 0.9 is 90.
    var asPercent: Double {
        get { Double(self * 100) }
        set { self = Float(newValue / 100) }
    }
}
