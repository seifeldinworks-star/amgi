import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Testing
@testable import DecksFeature

@MainActor
struct DeckConfigStepsTests {
    private func model() -> DeckConfigModel {
        DeckConfigModel(deckId: DeckID(1), deckName: "Steps")
    }

    @Test func secondsAndExistingUnitsParseAsMinutes() {
        #expect(model().parseSteps("30s 90S 1m 0.5h 0.25d 2") == [0.5, 1.5, 1, 30, 360, 2])
    }

    @Test func openingAndSavingPreservesSyncedFractionalSteps() {
        let model = model()
        let config = DeckConfig(config: .init(
            learnSteps: [0.5, 1.25, 10],
            relearnSteps: [0.25, 2.5]
        ))
        model.apply(config: config, context: .init())

        let saved = model.editedConfig(from: config)
        #expect(saved.config.learnSteps == [0.5, 1.25, 10])
        #expect(saved.config.relearnSteps == [0.25, 2.5])
    }

    @Test func formattingPreservesFloatPrecision() {
        let model = model()
        let steps: [Float] = [1 / 60, 20 / 60, 0.5, 1.5, 10, 0.123, 1 / 120]
        #expect(model.parseSteps(model.formatSteps(steps)) == steps)
        #expect(model.formatSteps([1, 10]) == "1m 10m")
    }

    @Test func formattingUsesTheLargestWholeUnitLikeDesktop() {
        let model = model()
        let steps: [Float] = [0.5, 1.5, 20 / 60, 1, 10, 60, 90, 1440, 1500, 2880]
        #expect(model.formatSteps(steps) == "30s 90s 20s 1m 10m 1h 90m 1d 25h 2d")
        #expect(model.formatSteps([0.123, 0]) == "0.123m 0m")
        #expect(model.formatSteps([2_097_153]) == "2097153m")
    }

    @Test func emptyStepsRemainEmpty() {
        let model = model()
        #expect(model.formatSteps([]).isEmpty)
        #expect(model.parseSteps("").isEmpty)
    }

    private func preset() -> DeckConfig {
        DeckConfig(config: .init(
            learnSteps: [1],
            fsrsParams6: (0..<21).map { Float($0) + 0.123456 },
            capAnswerTimeToSecs: 3,
            desiredRetention: 0.9,
            easyDaysPercentages: [0, 0.5, 1, 1, 1, 0.75, 1]
        ))
    }

    private func context(deckRetention: Float? = nil) -> DeckConfigsForUpdate {
        DeckConfigsForUpdate(
            currentDeck: .init(name: "d", configID: DeckConfigID(1), limits: .init(desiredRetention: deckRetention)),
            fsrs: true
        )
    }

    /// Opening options and saving used to raise 0% easy days to 50%, round the
    /// FSRS weights and copy the deck's own retention over the shared preset.
    @Test func savingWithoutAChangeWritesTheSameOptions() {
        let model = model()
        let config = preset()
        model.apply(config: config, context: context(deckRetention: 0.8))
        #expect(!model.hasUnsavedChanges)
        #expect(model.editedConfig(from: config) == config)
        #expect(model.editedLimits.desiredRetention == 0.8)
    }

    @Test func turningFsrsOffKeepsTheWeights() {
        let model = model()
        let config = preset()
        model.apply(config: config, context: context())
        model.fsrsEnabled = false
        #expect(model.hasUnsavedChanges)
        #expect(model.editedConfig(from: config).config.fsrsParams6 == config.config.fsrsParams6)
    }

    @Test func oneChangeLeavesEveryOtherOptionAlone() {
        let model = model()
        let config = preset()
        model.apply(config: config, context: context())
        model.newLimit.value = 77
        var expected = config
        expected.config.newPerDay = 77
        #expect(model.editedConfig(from: config) == expected)
    }

    @Test func retentionIsWrittenWhereItCameFrom() {
        let model = model()
        let config = preset()
        model.apply(config: config, context: context(deckRetention: 0.8))
        model.desiredRetentionPercent = 85
        #expect(model.editedLimits.desiredRetention == 0.85)
        #expect(model.editedConfig(from: config).config.desiredRetention == 0.9)

        model.apply(config: config, context: context())
        model.desiredRetentionPercent = 85
        #expect(model.editedLimits.desiredRetention == nil)
        #expect(model.editedConfig(from: config).config.desiredRetention == 0.85)
    }

    @Test func aLimitForTheDeckOrForTodayLeavesThePresetAlone() {
        let model = model()
        let config = preset()
        model.apply(config: config, context: context())
        model.newLimit.value = 50
        model.newLimit.scope = .deck
        #expect(model.newLimit.value == 50)
        #expect(model.editedConfig(from: config) == config)
        #expect(model.editedLimits.new == 50)

        model.newLimit.scope = .today
        model.newLimit.value = 5
        #expect(model.editedLimits == .init(newToday: 5, newTodayActive: true))
        #expect(model.hasUnsavedChanges)

        model.newLimit.scope = .preset
        #expect(!model.hasUnsavedChanges)
    }

    /// The engine still hands back a limit set for an earlier day. Saving used
    /// to send it along, which made it count again today.
    @Test func anEarlierDaysLimitIsOnlyOffered() {
        let model = model()
        let limits = DeckConfigsForUpdate.CurrentDeck.Limits(new: 30, newToday: 5)
        model.apply(config: preset(), context: .init(currentDeck: .init(limits: limits), fsrs: true))
        #expect(model.newLimit.value == 30)
        #expect(!model.hasUnsavedChanges)
        #expect(model.editedLimits == .init(new: 30))
        model.newLimit.scope = .today
        #expect(model.newLimit.value == 5)
    }

    @Test func theDayToIgnoreReviewsBeforeRoundTrips() throws {
        let model = model()
        var config = preset()
        config.config.ignoreRevlogsBeforeDate = "2024-02-29"
        model.apply(config: config, context: context())
        let day = try #require(model.ignoreReviewsBefore)
        #expect(Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: day)
            == DateComponents(year: 2024, month: 2, day: 29))
        #expect(!model.hasUnsavedChanges)
        model.ignoreReviewsBefore = nil
        #expect(model.editedConfig(from: config).config.ignoreRevlogsBeforeDate.isEmpty)

        config.config.ignoreRevlogsBeforeDate = "1970-01-01"
        model.apply(config: config, context: context())
        #expect(model.ignoreReviewsBefore == nil)
        #expect(!model.hasUnsavedChanges)
    }

    @Test func savingSendsWhatTheScreenShows() async throws {
        let sent = LockIsolated<UpdateDeckConfigsRequest?>(nil)
        let model = withDependencies {
            $0.deckClient.updateDeckConfigs = { request in sent.setValue(request) }
        } operation: {
            model()
        }
        var context = context()
        context.cardStateCustomizer = "custom"
        context.applyAllParentLimits = true
        model.apply(config: preset(), context: context)
        model.reviewLimit.scope = .deck
        model.reviewLimit.value = 90
        model.skipQuestionWhenReplayingAnswer = true
        model.rescheduleCards = true
        model.applyToChildren = true
        #expect(await model.saveConfig())

        let request = try #require(sent.value)
        #expect(request.targetDeckID == DeckID(1))
        #expect(request.mode == .applyToChildren)
        #expect(request.limits == .init(review: 90))
        #expect(request.configs.first?.config.skipQuestionWhenReplayingAnswer == true)
        #expect(request.cardStateCustomizer == "custom")
        #expect(request.applyAllParentLimits)
        #expect(request.fsrs)
        #expect(request.fsrsReschedule)
    }

    @Test func renamingThePresetKeepsUnsavedChanges() async {
        let model = withDependencies {
            $0.deckClient.selectDeckPreset = { _, _, _ in }
        } operation: {
            model()
        }
        let config = preset()
        model.apply(config: config, context: context())
        model.leechThreshold = 4
        model.renamePresetDraft = "Medicine"
        #expect(await model.renamePreset() == nil)
        #expect(model.currentPresetName == "Medicine")
        #expect(model.leechThreshold == 4)
        #expect(model.hasUnsavedChanges)
    }

    @Test func aWrongNumberOfWeightsIsRefused() {
        let model = model()
        model.fsrsWeightsText = "0.1, 0.2"
        #expect(!model.hasValidWeights)
        model.fsrsWeightsText = (0..<20).map(String.init).joined(separator: " ") + " x"
        #expect(!model.hasValidWeights)
        model.fsrsWeightsText = (0..<21).map(String.init).joined(separator: ", ")
        #expect(model.hasValidWeights)
    }
}
