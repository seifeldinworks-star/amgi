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
    /// What the form showed right after loading, to tell edits from defaults.
    @ObservationIgnored private var formBaseline: DeckConfig.Config?
    @ObservationIgnored private var loadedWeightsText = ""
    var isLoading = true
    var isSaving = false
    var loadError: String?
    var destination: DeckConfigDestination?

    var newLimit = ScopedValue(preset: 20)
    var reviewLimit = ScopedValue(preset: 200)
    var newCardsIgnoreReviewLimit = false
    var applyAllParentLimits = false

    var learningStepsText: String = "1m 10m"
    var graduatingGoodDays = 1
    var graduatingEasyDays = 4

    var relearningStepsText: String = "10m"
    var minimumLapseIntervalDays = 1
    var leechThreshold = 8
    var leechAction: LeechAction = .suspend

    var fsrsEnabled = false
    var desiredRetention: ScopedValue<Float> = ScopedValue(preset: 0.9)
    var historicalRetentionPercent: Double = 90
    /// Reviews before this day don't count for FSRS. Nil when all of them do.
    var ignoreReviewsBefore: Date?
    /// Moves the due dates of cards this save affects. Asked for on each save,
    /// never stored.
    var rescheduleCards = false
    var fsrsHealthCheck = false
    var fsrsWeightsText: String = ""
    var fsrsParamSearch: String = ""
    var isOptimizingFsrs = false
    @ObservationIgnored var optimizeGeneration = 0

    var applyToChildren = false

    // Preset CRUD — text-field draft state for the create/rename alerts.
    // (Presentation state itself lives in `destination`.)
    var isPresetMutating = false
    var newPresetName = ""
    var renamePresetDraft = ""

    // Bury
    var buryNew = true
    var buryReviews = true
    var buryInterdayLearning = false

    // Order
    var newCardInsertOrder: NewCardInsertOrder = .due
    var newCardGatherPriority: NewCardGatherPriority = .deck
    var newCardSortOrder: NewCardSortOrder = .template
    var newMix: ReviewMix = .mixWithReviews
    var reviewOrder: ReviewCardOrder = .day
    var interdayLearningMix: ReviewMix = .mixWithReviews

    // Timer
    var showTimer = false
    var capAnswerTimeToSecs = 60
    var stopTimerOnAnswer = true

    // Auto-Advance
    var secondsToShowQuestion: Double = 0
    var secondsToShowAnswer: Double = 0
    var questionAction: QuestionAction = .showAnswer
    var answerAction: AnswerAction = .buryCard
    var waitForAudio = false

    // Audio
    var disableAutoplay = false
    var skipQuestionWhenReplayingAnswer = false

    // Advanced
    var maximumReviewIntervalDays = 36500
    var initialEasePercent: Double = 250
    var intervalMultiplierPercent: Double = 100
    var hardMultiplierPercent: Double = 120
    var easyMultiplierPercent: Double = 130
    /// What is left of a card's interval after a lapse.
    var lapseMultiplierPercent: Double = 0

    // Easy Days — per-weekday FSRS workload (Mon..Sun, 0..100%).
    var easyDayPercentages: [Double] = Array(repeating: 100, count: 7)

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
        let escaped = (loaded?.config.name ?? deckName)
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "preset:\"\(escaped)\" -is:suspended"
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
        let cfg = config.config
        let limits = context.currentDeck?.limits ?? .init()
        newLimit = ScopedValue(
            preset: cfg.newPerDay,
            deck: limits.new,
            lastToday: limits.newToday,
            isTodayActive: limits.newTodayActive
        )
        reviewLimit = ScopedValue(
            preset: cfg.reviewsPerDay,
            deck: limits.review,
            lastToday: limits.reviewToday,
            isTodayActive: limits.reviewTodayActive
        )
        desiredRetention = ScopedValue(
            preset: cfg.desiredRetention > 0 ? cfg.desiredRetention : 0.9,
            deck: limits.desiredRetention
        )
        learningStepsText = formatSteps(cfg.learnSteps)
        relearningStepsText = formatSteps(cfg.relearnSteps)
        graduatingGoodDays = cfg.graduatingIntervalGood
        graduatingEasyDays = cfg.graduatingIntervalEasy
        minimumLapseIntervalDays = max(1, cfg.minimumLapseInterval)
        leechThreshold = max(1, cfg.leechThreshold)
        leechAction = cfg.leechAction

        newCardsIgnoreReviewLimit = context.newCardsIgnoreReviewLimit
        applyAllParentLimits = context.applyAllParentLimits
        fsrsHealthCheck = context.fsrsHealthCheck
        fsrsEnabled = context.fsrs

        historicalRetentionPercent = cfg.historicalRetention > 0 ? Double(cfg.historicalRetention * 100) : 90
        ignoreReviewsBefore = Self.day(from: cfg.ignoreRevlogsBeforeDate, in: .current)
        rescheduleCards = false

        fsrsWeightsText = formatWeights(currentWeights(from: cfg))
        fsrsParamSearch = cfg.paramSearch

        buryNew = cfg.buryNew
        buryReviews = cfg.buryReviews
        buryInterdayLearning = cfg.buryInterdayLearning

        newCardInsertOrder = cfg.newCardInsertOrder
        newCardGatherPriority = cfg.newCardGatherPriority
        newCardSortOrder = cfg.newCardSortOrder
        newMix = cfg.newMix
        reviewOrder = cfg.reviewOrder
        interdayLearningMix = cfg.interdayLearningMix

        showTimer = cfg.showTimer
        capAnswerTimeToSecs = max(1, cfg.capAnswerTimeToSecs)
        stopTimerOnAnswer = cfg.stopTimerOnAnswer

        secondsToShowQuestion = Double(cfg.secondsToShowQuestion)
        secondsToShowAnswer = Double(cfg.secondsToShowAnswer)
        questionAction = cfg.questionAction
        answerAction = cfg.answerAction

        maximumReviewIntervalDays = max(1, cfg.maximumReviewInterval)
        initialEasePercent = cfg.initialEase > 0 ? Double(cfg.initialEase * 100) : 250
        intervalMultiplierPercent = cfg.intervalMultiplier > 0 ? Double(cfg.intervalMultiplier * 100) : 100
        hardMultiplierPercent = cfg.hardMultiplier > 0 ? Double(cfg.hardMultiplier * 100) : 120
        easyMultiplierPercent = cfg.easyMultiplier > 0 ? Double(cfg.easyMultiplier * 100) : 130
        lapseMultiplierPercent = Double(cfg.lapseMultiplier * 100)
        disableAutoplay = cfg.disableAutoplay
        skipQuestionWhenReplayingAnswer = cfg.skipQuestionWhenReplayingAnswer
        waitForAudio = cfg.waitForAudio

        if cfg.easyDaysPercentages.count == 7 {
            // The engine only knows three levels; see `EasyDaysSection`.
            easyDayPercentages = cfg.easyDaysPercentages.map { $0 == 1 ? 100 : $0 == 0 ? 0 : 50 }
        } else {
            easyDayPercentages = Array(repeating: 100, count: 7)
        }

        loadedWeightsText = fsrsWeightsText
        formBaseline = formConfig(from: config).config
    }

    var hasUnsavedChanges: Bool {
        guard let loaded else { return false }
        return editedConfig(from: loaded.config) != loaded.config
            || editedLimits != (loaded.context.currentDeck?.limits ?? .init()).inEffect
            || newCardsIgnoreReviewLimit != loaded.context.newCardsIgnoreReviewLimit
            || applyAllParentLimits != loaded.context.applyAllParentLimits
            || fsrsHealthCheck != loaded.context.fsrsHealthCheck
            || fsrsEnabled != loaded.context.fsrs
    }

    /// `base` with only the fields the user changed on this screen written in.
    ///
    /// The form can show something other than what is stored (rounded weights,
    /// three levels of easy days), so writing every field back changed options
    /// nobody touched, and synced them.
    func editedConfig(from base: DeckConfig) -> DeckConfig {
        guard let formBaseline else { return base }
        let form = formConfig(from: base).config
        var updated = base
        func write<Value: Equatable>(_ field: WritableKeyPath<DeckConfig.Config, Value>) {
            let edited = form[keyPath: field]
            if edited != formBaseline[keyPath: field] { updated.config[keyPath: field] = edited }
        }
        write(\.newPerDay)
        write(\.reviewsPerDay)
        write(\.learnSteps)
        write(\.relearnSteps)
        write(\.graduatingIntervalGood)
        write(\.graduatingIntervalEasy)
        write(\.minimumLapseInterval)
        write(\.leechThreshold)
        write(\.leechAction)
        write(\.desiredRetention)
        write(\.historicalRetention)
        write(\.ignoreRevlogsBeforeDate)
        write(\.paramSearch)
        write(\.buryNew)
        write(\.buryReviews)
        write(\.buryInterdayLearning)
        write(\.newCardInsertOrder)
        write(\.newCardGatherPriority)
        write(\.newCardSortOrder)
        write(\.newMix)
        write(\.reviewOrder)
        write(\.interdayLearningMix)
        write(\.showTimer)
        write(\.capAnswerTimeToSecs)
        write(\.stopTimerOnAnswer)
        write(\.secondsToShowQuestion)
        write(\.secondsToShowAnswer)
        write(\.questionAction)
        write(\.answerAction)
        write(\.maximumReviewInterval)
        write(\.initialEase)
        write(\.intervalMultiplier)
        write(\.hardMultiplier)
        write(\.easyMultiplier)
        write(\.lapseMultiplier)
        write(\.disableAutoplay)
        write(\.skipQuestionWhenReplayingAnswer)
        write(\.waitForAudio)
        write(\.easyDaysPercentages)

        if fsrsWeightsText != loadedWeightsText {
            // Newer FSRS revisions write to params6; clear the older slots
            // so the backend uses the current generation.
            updated.config.fsrsParams6 = parseFloats(fsrsWeightsText)
            updated.config.fsrsParams5 = []
            updated.config.fsrsParams4 = []
        }
        return updated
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

    var desiredRetentionPercent: Double {
        get { Double(desiredRetention.value) * 100 }
        set { desiredRetention.value = Float(newValue / 100) }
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

    /// Every form field in config form, as the screen shows it.
    private func formConfig(from base: DeckConfig) -> DeckConfig {
        var updated = base
        var cfg = updated.config
        cfg.newPerDay = newLimit.preset
        cfg.reviewsPerDay = reviewLimit.preset
        cfg.learnSteps = parseSteps(learningStepsText)
        cfg.relearnSteps = parseSteps(relearningStepsText)
        cfg.graduatingIntervalGood = graduatingGoodDays
        cfg.graduatingIntervalEasy = graduatingEasyDays
        cfg.minimumLapseInterval = minimumLapseIntervalDays
        cfg.leechThreshold = leechThreshold
        cfg.leechAction = leechAction
        cfg.desiredRetention = desiredRetention.preset
        cfg.historicalRetention = Float(historicalRetentionPercent / 100)
        cfg.ignoreRevlogsBeforeDate = ignoreReviewsBefore?.formatted(Self.dayFormat(in: .current)) ?? ""
        cfg.paramSearch = fsrsParamSearch.trimmingCharacters(in: .whitespacesAndNewlines)

        cfg.buryNew = buryNew
        cfg.buryReviews = buryReviews
        cfg.buryInterdayLearning = buryInterdayLearning

        cfg.newCardInsertOrder = newCardInsertOrder
        cfg.newCardGatherPriority = newCardGatherPriority
        cfg.newCardSortOrder = newCardSortOrder
        cfg.newMix = newMix
        cfg.reviewOrder = reviewOrder
        cfg.interdayLearningMix = interdayLearningMix

        cfg.showTimer = showTimer
        cfg.capAnswerTimeToSecs = capAnswerTimeToSecs
        cfg.stopTimerOnAnswer = stopTimerOnAnswer

        cfg.secondsToShowQuestion = Float(max(0, secondsToShowQuestion))
        cfg.secondsToShowAnswer = Float(max(0, secondsToShowAnswer))
        cfg.questionAction = questionAction
        cfg.answerAction = answerAction

        cfg.maximumReviewInterval = maximumReviewIntervalDays
        cfg.initialEase = Float(initialEasePercent / 100)
        cfg.intervalMultiplier = Float(intervalMultiplierPercent / 100)
        cfg.hardMultiplier = Float(hardMultiplierPercent / 100)
        cfg.easyMultiplier = Float(easyMultiplierPercent / 100)
        cfg.lapseMultiplier = Float(lapseMultiplierPercent / 100)
        cfg.disableAutoplay = disableAutoplay
        cfg.skipQuestionWhenReplayingAnswer = skipQuestionWhenReplayingAnswer
        cfg.waitForAudio = waitForAudio

        cfg.easyDaysPercentages = easyDayPercentages.map { Float($0 / 100) }

        updated.config = cfg
        return updated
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
        guard let loaded else { return nil }
        guard hasValidWeights || fsrsWeightsText == loadedWeightsText else {
            destination = .alert(.saveFailed(L("FSRS weights must be 17, 19 or 21 numbers. Leave the field empty to use the defaults.")))
            return nil
        }
        return UpdateDeckConfigsRequest(
            targetDeckID: deckId,
            configs: [editedConfig(from: loaded.config)],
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
