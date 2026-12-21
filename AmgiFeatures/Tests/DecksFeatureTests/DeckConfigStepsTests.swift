import AnkiKit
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
        #expect(model.editedDeckRetention == nil)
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
        model.newCardsPerDay = 77
        var expected = config
        expected.config.newPerDay = 77
        #expect(model.editedConfig(from: config) == expected)
    }

    @Test func retentionIsWrittenWhereItCameFrom() {
        let model = model()
        let config = preset()
        model.apply(config: config, context: context(deckRetention: 0.8))
        model.desiredRetentionPercent = 85
        #expect(model.editedDeckRetention == 0.85)
        #expect(model.editedConfig(from: config).config.desiredRetention == 0.9)

        model.apply(config: config, context: context())
        model.desiredRetentionPercent = 85
        #expect(model.editedDeckRetention == nil)
        #expect(model.editedConfig(from: config).config.desiredRetention == 0.85)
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
