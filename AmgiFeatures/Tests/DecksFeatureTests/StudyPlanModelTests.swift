//
//  StudyPlanModelTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import AppCore
import ConcurrencyExtras
@testable import DecksFeature
import Dependencies
import Foundation
import Testing
import UI

@MainActor
@Suite("Custom study and exam plan")
struct StudyPlanModelTests {
    @Test func leechesComeBackOnlyWhenAsked() async {
        let calls = LockIsolated<[String]>([])
        await withDependencies {
            $0.cardClient.search = { $0.contains("is:suspended") && !$0.contains("-is:suspended") ? [CardID(1), CardID(2)] : [CardID(3)] }
            $0.cardClient.unsuspend = { ids in calls.withValue { $0.append("unsuspend \(ids.count)") } }
            $0.deckClient.buildFilteredDeck = { _, cards in
                calls.withValue { $0.append(cards.search) }
                return DeckID(9)
            }
        } operation: {
            let model = CustomStudyModel(deck: nil)
            model.mode = .leeches
            await model.count()
            #expect(model.suspendedLeeches == 2)
            #expect(model.sessionSize == 1)
            #expect(await model.start() == DeckID(9))
            #expect(calls.value == ["tag:leech"])

            model.bringsBackLeeches = true
            #expect(model.sessionSize == 3)
            #expect(await model.start() == DeckID(9))
            #expect(calls.value == ["tag:leech", "unsuspend 2", "tag:leech"])
        }
    }

    @Test func aTagHasToBeChosenFirst() async {
        await withDependencies { $0.cardClient.search = { _ in [CardID(1)] } } operation: {
            let model = CustomStudyModel(deck: nil)
            model.mode = .tag
            await model.count()
            #expect(model.sessionSize == 0)
            #expect(await model.start() == nil)
            model.tag = "Heart"
            await model.count()
            #expect(model.sessionSize == 1)
        }
    }

    @Test func onlyWhatChangedIsCountedAgain() async {
        let searches = LockIsolated(0)
        await withDependencies { $0.cardClient.search = { _ in searches.withValue { $0 += 1 }; return [CardID(1)] } } operation: {
            let model = CustomStudyModel(deck: nil)
            await model.count()
            let first = searches.value
            model.aheadDays += 1
            #expect(model.count(of: .ahead) == nil)
            await model.count()
            #expect(searches.value == first + 1)
            #expect(model.count(of: .ahead) == 1)
        }
    }

    @Test func aFailureIsShown() async {
        struct Failure: Error {}
        await withDependencies { $0.deckClient.buildFilteredDeck = { _, _ in throw Failure() } } operation: {
            let model = CustomStudyModel(deck: nil)
            #expect(await model.start() == nil)
            #expect(model.errorMessage != nil)
        }
    }

    @Test func theLibrarySaysWhenTheLimitIsTooLow() {
        let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now) ?? .now
        let date = Calendar.current.date(byAdding: .day, value: 17, to: noon) ?? noon
        let plan = ExamPlan(name: "Step 1", date: date, deckID: DeckID(1), reviewDays: 7)
        let pace = ExamPace(plan, newCards: 400, today: noon)
        #expect(pace.perDay == 40)
        #expect(DeckListModel.badge(plan, pace, newLimit: 20).isBehind)
        #expect(!DeckListModel.badge(plan, pace, newLimit: 40).isBehind)
        #expect(DeckListModel.badge(plan, pace, newLimit: 40).caption.contains("40"))
        #expect(!DeckListModel.badge(plan, ExamPace(plan, newCards: 0), newLimit: 0).isBehind)
    }
}
