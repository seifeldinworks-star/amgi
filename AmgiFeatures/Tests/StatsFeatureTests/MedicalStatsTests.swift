//
//  MedicalStatsTests.swift
//  StatsFeatureTests
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import ConcurrencyExtras
import Dependencies
import Foundation
import StatsCharts
@testable import StatsFeature
import Testing

@MainActor
struct MedicalStatsTests {
    @Test func anotherPeriodIsCountedWithoutReadingAgain() async {
        let reads = LockIsolated(0)
        let model = withDependencies {
            $0.statsClient.studyData = {
                reads.withValue { $0 += 1 }
                return StudyData(cards: [], reviews: [])
            }
            $0.rwkvWeightsClient.file = { nil }
        } operation: { MedicalStatsModel() }
        await model.load(model.query(at: 1))
        model.track = .usmle
        model.period = .week
        await model.load(model.query(at: 1))
        #expect(model.report?.days == 7)
        #expect(reads.value == 1)
        await model.load(model.query(at: 2))
        #expect(reads.value == 2)
        #expect(!model.isLoading)
    }

    /// One learned card of which FSRS expects 90%, and RWKV whatever `duel` says.
    private func model(duel: @escaping @Sendable () throws -> EngineDuel) -> (MedicalStatsModel, LockIsolated<URL?>) {
        let file = LockIsolated<URL?>(nil)
        let model = withDependencies {
            $0.statsClient.studyData = {
                StudyData(
                    decks: ["AnKing"], notes: [.init(id: NoteID(1), tags: [])],
                    cards: [.init(id: CardID(1), note: 0, recall: 0.9)]
                )
            }
            $0.statsClient.engineDuel = { _ in try duel() }
            $0.rwkvWeightsClient.file = { file.value }
            $0.rwkvWeightsClient.download = { file.setValue(URL(filePath: "/weights")) }
            $0.rwkvWeightsClient.remove = { file.setValue(nil) }
        } operation: { MedicalStatsModel() }
        return (model, file)
    }

    private nonisolated static func duel(
        _ verdict: MemoryTrial.Verdict, recall: [CardID: Double] = [:], holds: Bool = true
    ) -> EngineDuel {
        let contest = EngineDuel.Contest(
            gain: .init(share: 0.05, low: 0.02, high: 0.08), periods: [0.05],
            checks: .init(isEnough: true, isBetter: true, isSteady: true, isCurrent: true), verdict: verdict
        )
        return EngineDuel(
            predictions: 2000, days: 90, known: contest, dates: contest,
            comingBack: .init(answers: 0, recalled: 0, fsrs: 0, rwkv: 0),
            sure: .init(answers: 200, recalled: 0.97, holds: holds), recall: recall
        )
    }

    @Test func rwkvIsUsedOnceItIsHereAndBetter() async {
        let (model, _) = model { Self.duel(.passed, recall: [CardID(1): 0.4]) }
        let query = model.query(at: 1)
        await model.load(query)
        #expect(model.duel == nil && !model.usesRwkv)
        #expect(model.report?.all.tally.recall == 0.9)

        await model.downloadRwkv(for: query)
        #expect(model.usesRwkv && !model.isLoading)
        #expect(model.report?.all.tally.recall == 0.4)
        #expect(model.known(in: nil)?.retrievability == [40: 1] && model.known(in: "AnKing")?.sumByCard == 0.4)
        #expect(model.known(in: "An")?.retrievability == [:])

        await model.removeRwkv(for: query)
        #expect(model.duel == nil && model.known(in: nil) == nil)
        #expect(model.report?.all.tally.recall == 0.9)
    }

    @Test func theForgettingCurvesComeFromTheEngineThatSetsTheDates() async {
        let curve = ForgettingCurve(lasts: 9, span: 27, recall: [1, 0.8])
        for (verdict, expected) in [(MemoryTrial.Verdict.passed, [curve]), (.failed, [])] {
            let model = withDependencies {
                $0.statsClient.studyData = {
                    StudyData(
                        decks: ["AnKing", "AnKing::Heart", "German"], notes: [.init(id: NoteID(1), tags: [])],
                        cards: [
                            .init(id: CardID(1), note: 0, deck: 0, recall: 0.9), .init(id: CardID(2), note: 0, deck: 1, recall: 0.9),
                            .init(id: CardID(3), note: 0, deck: 1, recall: nil), .init(id: CardID(4), note: 0, deck: 2, recall: 0.9),
                        ]
                    )
                }
                $0.statsClient.engineDuel = { _ in Self.duel(verdict) }
                $0.statsClient.rwkvFading = { cards in
                    #expect(cards == [CardID(1), CardID(2)])
                    return [curve]
                }
                $0.rwkvWeightsClient.file = { URL(filePath: "/weights") }
            } operation: { MedicalStatsModel() }
            await model.loadFading(in: "AnKing")
            #expect(model.fading.isEmpty && model.version == 0)
            await model.load(model.query(at: 1))
            #expect(model.version == 1)
            await model.loadFading(in: "AnKing")
            #expect(model.fading == expected)
        }
    }

    @Test func aMissCountsEachPromiseByItsAnswers() {
        let promises: [EngineDuel.Promise] = [
            .init(answers: 30, promised: 0.5, recalled: 0.4), .init(answers: 10, promised: 0.9, recalled: 0.92),
        ]
        #expect(abs(promises.miss - (30 * 0.1 + 10 * 0.02) / 40) < 1e-9)
        #expect([EngineDuel.Promise]().miss == 0)
    }

    @Test func rwkvIsOutAsSoonAsItFallsBehind() async {
        let isBetter = LockIsolated(true)
        let (model, file) = model { isBetter.value ? Self.duel(.passed, recall: [CardID(1): 0.4]) : Self.duel(.failed) }
        file.setValue(URL(filePath: "/weights"))
        await model.load(model.query(at: 1))
        #expect(model.report?.all.tally.recall == 0.4)
        isBetter.setValue(false)
        await model.load(model.query(at: 2))
        #expect(!model.usesRwkv && model.duel?.known.verdict == .failed)
        #expect(model.report?.all.tally.recall == 0.9)
    }

    @Test(arguments: [true, false])
    func dueCardsWaitOnlyWhileBeingSureProvesRight(holds: Bool) async {
        let model = withDependencies {
            $0.statsClient.studyData = {
                StudyData(
                    decks: ["AnKing"], notes: [.init(id: NoteID(1), tags: [])],
                    cards: [.init(id: CardID(1), note: 0, isDue: true, recall: 0.5)]
                )
            }
            $0.statsClient.engineDuel = { _ in Self.duel(.passed, recall: [CardID(1): 0.99], holds: holds) }
            $0.statsClient.studyPace = { StudyPace() }
            $0.rwkvWeightsClient.file = { URL(filePath: "/weights") }
            $0.questionLogClient.load = { QuestionLog() }
        } operation: { MedicalStatsModel() }
        await model.planToday(at: 1, minutes: 20, exam: .step1)
        #expect(model.today?.waiting == (holds ? 1 : 0))
        #expect(model.today?.cards.count == (holds ? 0 : 1))
        #expect(model.errorMessage == nil)
    }

    @Test func todaysPlanKeepsToTodaysDecks() async {
        let profile = UUID().uuidString
        let tree = [
            DeckTreeNode(id: DeckID(1), name: "AnKing", fullName: "AnKing"),
            DeckTreeNode(id: DeckID(2), name: "German", fullName: "German"),
        ]
        var decks = TodayDecks()
        decks.turn(DeckID(2), on: false, in: tree)
        decks.save(profileID: profile)
        defer { TodayDecks().save(profileID: profile) }
        await withDependencies {
            $0.deckClient.fetchTree = { tree }
            $0.statsClient.studyData = {
                StudyData(
                    decks: ["AnKing", "German"], notes: [.init(id: NoteID(1), tags: []), .init(id: NoteID(2), tags: [])],
                    cards: [
                        .init(id: CardID(1), note: 0, deck: 0, isDue: true, recall: 0.5),
                        .init(id: CardID(2), note: 1, deck: 1, isDue: true, recall: 0.5),
                    ]
                )
            }
            $0.statsClient.studyPace = { StudyPace() }
            $0.rwkvWeightsClient.file = { nil }
            $0.questionLogClient.load = { QuestionLog() }
        } operation: {
            let store = CollectionStore(profileID: { profile })
            let model = withDependencies { $0.collectionStore = store } operation: { MedicalStatsModel() }
            await model.planToday(at: 1, minutes: 20, exam: .step1)
            #expect(model.today?.cards.map(\.id) == [CardID(1)])
            #expect(model.errorMessage == nil)
        }
    }

    @Test func withoutAResultTheStatisticsStayWithFsrs() async {
        struct Failure: LocalizedError { var errorDescription: String? { "Broken file" } }
        let (model, file) = model { throw Failure() }
        file.setValue(URL(filePath: "/weights"))
        await model.load(model.query(at: 1))
        #expect(model.report?.all.tally.recall == 0.9)
        #expect(model.duel == nil && model.errorMessage == "Broken file")
    }

    @Test func studyingBringsSuspendedCardsBackFirst() async {
        let calls = LockIsolated<[String]>([])
        let model = withDependencies {
            $0.cardClient.unsuspend = { ids in calls.withValue { $0.append("unsuspend \(ids.map(\.rawValue))") } }
            $0.deckClient.fillFilteredDeck = { name, ids, order in
                calls.withValue { $0.append("\(name) \(ids.map(\.rawValue)) \(order)") }
                return DeckID(9)
            }
        } operation: { MedicalStatsModel() }
        let cards = [StudyData.Card(id: CardID(1), note: 0, isSuspended: true), .init(id: CardID(2), note: 0)]
        #expect(await model.prepareToStudy(cards, deckName: "Focus") == DeckID(9))
        #expect(calls.value == ["unsuspend [1]", "Focus [1, 2] listed"])
    }

    @Test func aQuestionTakesTheSystemOfMostOfItsCards() {
        func note(_ id: Int64, _ tags: String) -> NoteRecord {
            NoteRecord(id: NoteID(id), guid: "", mid: NotetypeID(1), mod: 0, tags: tags, fields: [])
        }
        let systems = AddQuestionsModel.systems(of: ["1", "2", "3"], bank: .uworld, in: [
            note(1, "#AK_Step1_v12::#UWorld::Step::1 #AK_Step1_v12::^Systems::Renal"),
            note(2, "#AK_Step1_v12::#UWorld::Step::1 #AK_Step1_v12::^Systems::Renal"),
            note(3, "#AK_Step1_v12::#UWorld::Step::1 #AK_Step1_v12::^Systems::Cardio"),
            note(4, "#AK_Step1_v12::#UWorld::COMLEX::2 #AK_Step1_v12::^Systems::Cardio"),
            note(5, "#AK_Step1_v12::#UWorld::Step::3"),
        ])
        #expect(systems == ["1": .renal])
    }

    @Test func savingWritesTheLogAndLeavesTheCardsAlone() async {
        let log = LockIsolated(QuestionLog())
        let model = withDependencies {
            $0.date.now = Date(timeIntervalSince1970: 0)
            Self.collection(&$0)
            $0.questionLogClient.load = { log.value }
            $0.questionLogClient.save = { log.setValue($0) }
        } operation: { AddQuestionsModel() }
        model.text = "17247 5604"
        #expect(!model.canSave)
        await model.lookUp()
        model.systemOfUnknown = .renal
        await model.save(correct: false, wasSure: true)

        #expect(log.value.solved.map(\.answer.system) == [.renal, .renal])
        #expect(log.value.solved.map(\.answer.wasSure) == [true, true])
        #expect(model.savedCount == 2)
        #expect(model.text.isEmpty)
        // The text field was emptied, which looks up again: the cards stay.
        await model.lookUp()
        #expect(model.cards.ids == [11, 12, 21].map { CardID($0) })
        #expect(model.savedCount == 2)
    }

    /// Note 1 has two cards, one of them suspended; note 2 has one, suspended.
    private static func collection(_ values: inout DependencyValues, calls: LockIsolated<[String]> = .init([])) {
        values.noteClient.search = { _, _ in [NoteID(1), NoteID(2)] }
        values.noteClient.fetchAll = { ids in
            ids.map {
                NoteRecord(id: $0, guid: "", mid: NotetypeID(1), mod: 0, tags: "#AK_Step1_v12::#UWorld::Step::17247", fields: [])
            }
        }
        values.cardClient.search = { ($0.contains("is:suspended") ? [12, 21] : [11, 12, 21]).map { CardID($0) } }
        // Card 22 is one that the search did not name.
        values.cardClient.idsOfNotes = { $0 == [NoteID(1)] ? [CardID(11), CardID(12)] : [CardID(21), CardID(22)] }
        values.cardClient.unsuspend = { ids in calls.withValue { $0.append("unsuspend \(ids.map(\.rawValue))") } }
        values.cardClient.setDeck = { ids, deck in
            calls.withValue { $0.append("move \(ids.map(\.rawValue)) to \(deck.rawValue)") }
        }
        values.deckClient.fillFilteredDeck = { _, ids, order in
            calls.withValue { $0.append("study \(ids.map(\.rawValue)) \(order)") }
            return DeckID(9)
        }
    }

    @Test func addingTouchesOnlyTheTickedCards() async {
        let calls = LockIsolated<[String]>([])
        let model = withDependencies { Self.collection(&$0, calls: calls) } operation: { AddQuestionsModel() }
        model.text = "17247 5604"
        await model.lookUp()
        #expect(model.cards.questionsWithoutCards == 1)
        #expect(model.toAdd == [CardID(12), CardID(21)])

        model.toggle(NoteID(2))
        // Coming back from Show Notes looks up again.
        await model.lookUp()
        await model.add()
        #expect(calls.value == ["unsuspend [12]"])
        #expect(model.addedCount == 1 && model.toAdd.isEmpty)

        model.toggleAll()
        #expect(model.addedCount == nil && model.toAdd == [CardID(21)])
        model.toggleAll()
        #expect(model.cards.ids.isEmpty && model.toAdd.isEmpty)
    }

    @Test func aChosenDeckGetsTheTickedCards() async {
        let calls = LockIsolated<[String]>([])
        let model = withDependencies { Self.collection(&$0, calls: calls) } operation: { AddQuestionsModel() }
        model.text = "17247"
        await model.lookUp()
        model.toggle(NoteID(2))
        model.deckID = DeckID(5)
        await model.add()
        #expect(calls.value == ["move [11, 12] to 5", "unsuspend [12]"])
        #expect(model.addedCount == 2 && model.toAdd.isEmpty)
    }

    @Test func aDeckThatIsGoneLeavesTheCardsSuspended() async {
        struct Gone: Error {}
        let calls = LockIsolated<[String]>([])
        let model = withDependencies {
            Self.collection(&$0, calls: calls)
            $0.cardClient.setDeck = { _, _ in throw Gone() }
        } operation: { AddQuestionsModel() }
        model.text = "17247"
        await model.lookUp()
        model.deckID = DeckID(5)
        await model.add()
        #expect(calls.value.isEmpty)
        #expect(model.errorMessage != nil && model.addedCount == nil)
    }

    /// The engine ignores case, the ids of AMBOSS do not.
    @Test func aQuestionThatOnlyDiffersInCaseIsNotListed() async {
        let model = withDependencies {
            Self.collection(&$0)
            $0.noteClient.fetchAll = { _ in
                [(1, "0jae_4"), (2, "0jaE_4")].map { id, question in
                    NoteRecord(id: NoteID(id), guid: "", mid: NotetypeID(1), mod: 0, tags: "#AK_Step1_v12::#AMBOSS::\(question)", fields: [])
                }
            }
        } operation: { AddQuestionsModel() }
        model.bank = .amboss
        model.text = "0jae_4"
        await model.lookUp()
        #expect(model.cards.notes.map(\.id) == [NoteID(1)])
    }

    @Test func aSearchFromAMBOSSShowsItsCardsButNoQuestions() async {
        let searches = LockIsolated<[String]>([])
        let calls = LockIsolated<[String]>([])
        let model = withDependencies {
            Self.collection(&$0, calls: calls)
            let search = $0.cardClient.search
            $0.cardClient.search = { query in
                searches.withValue { $0.append(query) }
                return try await search(query)
            }
        } operation: { AddQuestionsModel() }
        model.bank = .amboss
        model.text = "nid:1494 OR nid:1495"
        await model.lookUp()

        #expect(searches.value == ["nid:1494,1495", "(nid:1494,1495) is:suspended"])
        #expect(model.found.ids.isEmpty && !model.canSave)
        #expect(model.cards.questionsWithoutCards == 0)
        #expect(await model.study() == DeckID(9))
        #expect(calls.value == ["unsuspend [12, 21]", "study [11, 12, 21] leastLikelyRemembered"])
        #expect(model.cards.suspended.isEmpty)
    }
}
