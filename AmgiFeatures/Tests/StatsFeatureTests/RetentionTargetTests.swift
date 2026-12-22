//
//  RetentionTargetTests.swift
//  StatsFeatureTests
//

import AnkiKit
@testable import StatsFeature
import Testing

@MainActor
@Suite("The target on the memory card")
struct RetentionTargetTests {
    private func preset(_ id: Int64, _ target: Float, used: Int = 1) -> DeckConfigsForUpdate.ConfigWithExtra {
        var config = DeckConfig()
        config.id = DeckConfigID(id)
        config.config.desiredRetention = target
        return .init(config: config, useCount: used)
    }

    @Test func aDeckShowsItsOwnTarget() {
        var context = DeckConfigsForUpdate(
            allConfig: [preset(1, 0.9), preset(2, 0.8)], currentDeck: .init(configID: DeckConfigID(2)), fsrs: true
        )
        #expect(StatsDashboardModel.target(in: context, ofOneDeck: true) == 0.8)
        context.currentDeck?.limits = .init(desiredRetention: 0.95)
        #expect(StatsDashboardModel.target(in: context, ofOneDeck: true) == 0.95)
    }

    @Test func theCollectionShowsOneOnlyWhenAllPresetsAgree() {
        var context = DeckConfigsForUpdate(allConfig: [preset(1, 0.9), preset(2, 0.8)], fsrs: true)
        #expect(StatsDashboardModel.target(in: context, ofOneDeck: false) == nil)
        context.allConfig[1].useCount = 0
        #expect(StatsDashboardModel.target(in: context, ofOneDeck: false) == 0.9)
        context.fsrs = false
        #expect(StatsDashboardModel.target(in: context, ofOneDeck: false) == nil)
    }
}
