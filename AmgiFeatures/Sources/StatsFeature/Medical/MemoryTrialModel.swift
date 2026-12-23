//
//  MemoryTrialModel.swift
//  StatsFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation

@Observable
@MainActor
final class MemoryTrialModel {
    enum State: Equatable {
        case ready, running
        case done(MemoryTrial, MemoryTrialGroups)
    }

    private(set) var state = State.ready
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient

    var trial: MemoryTrial? {
        if case .done(let trial, _) = state { trial } else { nil }
    }

    /// Only reads the collection: no card and no date changes.
    func run(on digest: StudyDigest) async {
        guard state != .running else { return }
        state = .running
        do {
            let groups = await Self.sort(digest)
            state = .done(try await statsClient.memoryTrial(groups.cards), groups)
        } catch {
            state = .ready
            errorMessage = error.localizedDescription
        }
    }

    @concurrent
    private static func sort(_ digest: StudyDigest) async -> MemoryTrialGroups { MemoryTrialGroups(digest) }
}

/// The one system and the one topic each learned card teaches in the trial.
/// The statistics count a card everywhere it belongs; here it has to be in one
/// place, or its answers would count twice.
struct MemoryTrialGroups: Equatable, Sendable {
    struct Topic: Hashable, Sendable {
        let system: MedicalSystem?
        /// Nil for the cards of a system without a topic.
        let name: String?
    }

    private(set) var cards: [MemoryTrial.Card] = []
    /// By their numbers in `cards`.
    private(set) var topics: [Topic] = []

    /// What is no medicine comes after the systems.
    static let systems: [MedicalSystem?] = MedicalSystem.allCases.map(Optional.some) + [nil]

    init(_ digest: StudyDigest) {
        var places: [Topic: Int] = [:]
        for card in digest.data.cards where card.isStarted {
            let facts = digest.facts[card.note]
            // The first says most about the note.
            let system = facts.systems.first
            let named = facts.topics.lazy.map { digest.topics[$0] }
            let fitting = named.first { topic in system.map { topic.systems.contains($0) } ?? true }
            let topic = Topic(system: system, name: (fitting ?? named.first)?.name)
            let place = places[topic, default: topics.count]
            if place == topics.count {
                places[topic] = place
                topics.append(topic)
            }
            cards.append(.init(id: card.id, system: Self.systems.firstIndex(of: system) ?? 0, topic: place))
        }
    }

    struct Weak<Group: Equatable>: Equatable {
        let group: Group
        /// How much shorter its cards last than the others.
        let shorter: Double
    }

    /// The systems that surely fade faster than the rest, the worst first.
    func weakSystems(in trial: MemoryTrial) -> [Weak<MedicalSystem>] {
        Self.weak(trial.systems, names: Self.systems)
    }

    func weakTopics(in trial: MemoryTrial, limit: Int) -> [Weak<Topic>] {
        Array(Self.weak(trial.topics, names: topics.map { $0.name == nil ? nil : $0 }).prefix(limit))
    }

    private static func weak<Group: Equatable>(
        _ standings: [MemoryTrial.Standing?], names: [Group?]
    ) -> [Weak<Group>] {
        zip(standings, names).compactMap { standing, name in
            guard let standing, let name, standing.isClear, standing.lasting < 1 else { return nil }
            return Weak(group: name, shorter: 1 - standing.lasting)
        }
        .sorted { $0.shorter > $1.shorter }
    }
}
