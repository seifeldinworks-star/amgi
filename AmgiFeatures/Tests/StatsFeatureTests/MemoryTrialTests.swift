//
//  MemoryTrialTests.swift
//  StatsFeatureTests
//

import AnkiClients
import AnkiKit
import ConcurrencyExtras
import Dependencies
import Foundation
@testable import StatsFeature
import Testing

@MainActor
struct MemoryTrialTests {
    private let renal = "#AK_Step1_v12::^Systems::Renal", cardio = "#AK_Step1_v12::^Systems::Cardio"
    private func topic(_ name: String) -> String { "#AK_Step1_v12::#FirstAid::07_Cardiovascular::04_Path::01_\(name)" }

    /// One started card for each list of tags, and one that was never seen.
    private func digest(_ notes: [[String]], deck: String = "AnKing") -> StudyDigest {
        var data = StudyData(decks: [deck])
        for (index, tags) in (notes + [[renal]]).enumerated() {
            let start = data.tags.count
            data.tags += tags
            data.notes.append(.init(id: NoteID(Int64(index)), tags: Array(data.tags.indices)[start...]))
            data.cards.append(.init(id: CardID(Int64(index)), note: index, isStarted: index < notes.count))
        }
        return StudyDigest(data)
    }

    private func trial(
        _ verdict: MemoryTrial.Verdict = .passed, systems: [MemoryTrial.Standing?] = [],
        topics: [MemoryTrial.Standing?] = []
    ) -> MemoryTrial {
        MemoryTrial(
            predictions: 2000, days: 90, gain: .init(share: 0.01, low: 0.005, high: 0.015),
            gainFromGroups: .init(share: 0.005, low: 0.002, high: 0.008),
            weakest: .init(answers: 300, recalled: 0.8, fsrs: 0.85, layers: 0.81),
            checks: .init(isEnough: true, isBetter: true, isSteady: true, isFromGroups: true),
            verdict: verdict, systems: systems, topics: topics
        )
    }

    @Test func everyLearnedCardHasOneSystemAndOneTopic() {
        let groups = MemoryTrialGroups(digest([[topic("Murmurs"), renal], [topic("Murmurs")], [topic("Shock")], [cardio]]))
        #expect(groups.cards.map(\.id.rawValue) == [0, 1, 2, 3], "the card that was never seen is left out")
        #expect(groups.cards.allSatisfy { groups.topics.indices.contains($0.topic) })
        // A topic is in one system only, or the two would share answers.
        for card in groups.cards {
            #expect(MemoryTrialGroups.systems[card.system] == groups.topics[card.topic].system)
        }
        #expect(groups.cards[1].topic != groups.cards[2].topic)
        #expect(groups.cards[1].system == groups.cards[2].system)
        #expect(groups.topics[groups.cards[3].topic].name == nil)
    }

    @Test func whatIsNoMedicineIsSortedByDeck() {
        let groups = MemoryTrialGroups(digest([[], []], deck: "Spanish::Verbs"))
        #expect(groups.topics == [.init(system: nil, name: "Verbs")])
        #expect(groups.cards.map(\.system) == [MedicalSystem.allCases.count, MedicalSystem.allCases.count])
    }

    @Test func onlyWhatSurelyFadesFasterIsListed() {
        let groups = MemoryTrialGroups(digest([[topic("Murmurs")], [topic("Shock")], [cardio]]))
        var systems = [MemoryTrial.Standing?](repeating: nil, count: MedicalSystem.allCases.count + 1)
        systems[0] = .init(lasting: 0.9, isClear: true)
        systems[1] = .init(lasting: 0.6, isClear: true)
        systems[2] = .init(lasting: 0.5, isClear: false)
        systems[3] = .init(lasting: 1.4, isClear: true)
        let topics = [0.6, 0.7, 0.5].map { MemoryTrial.Standing(lasting: $0, isClear: true) }
        let result = trial(systems: systems, topics: topics)
        #expect(groups.weakSystems(in: result).map(\.group) == [MedicalSystem.allCases[1], MedicalSystem.allCases[0]])
        #expect(groups.weakTopics(in: result, limit: 5).compactMap(\.group.name) == ["Murmurs", "Shock"])
        #expect(groups.weakTopics(in: result, limit: 1).count == 1)
    }

    @Test func theTestAsksForTheLearnedCards() async {
        let asked = LockIsolated<[Int64]>([])
        let result = trial()
        let model = withDependencies {
            $0.statsClient.memoryTrial = { cards in
                asked.setValue(cards.map(\.id.rawValue))
                return result
            }
        } operation: { MemoryTrialModel() }
        #expect(model.trial == nil)
        await model.run(on: digest([[renal], [cardio]]))
        #expect(asked.value == [0, 1])
        #expect(model.trial == result)
        #expect(model.errorMessage == nil)
    }

    @Test func aFailureCanBeTriedAgain() async {
        struct Failure: LocalizedError { var errorDescription: String? { "No engine" } }
        let model = withDependencies {
            $0.statsClient.memoryTrial = { _ in throw Failure() }
        } operation: { MemoryTrialModel() }
        await model.run(on: digest([[renal]]))
        #expect(model.state == .ready)
        #expect(model.errorMessage == "No engine")
    }
}
