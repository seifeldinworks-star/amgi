//
//  QuestionList.swift
//  AnkiKit
//

import Foundation

/// The exam an AnKing tag is for.
public enum QuestionExam: String, CaseIterable, Sendable, Identifiable {
    case step1 = "Step 1"
    case step2 = "Step 2"
    case step3 = "Step 3"

    public var id: String { rawValue }

    /// Nil for a tag that names none.
    public init?(tag: String) {
        guard let exam = Self.allCases.first(where: { tag.hasPrefix($0.tagPrefix) }) else { return nil }
        self = exam
    }

    private var tagPrefix: String {
        switch self {
        case .step1: "#AK_Step1_"
        case .step2: "#AK_Step2_"
        case .step3: "#AK_Step3_"
        }
    }
}

/// The question bank questions that some notes were made from, to solve them
/// there.
public struct QuestionList: Equatable, Sendable {
    public struct Group: Hashable, Sendable {
        public let bank: QuestionBank
        /// Nil for tags that name none.
        public let exam: QuestionExam?

        public init(bank: QuestionBank, exam: QuestionExam?) {
            self.bank = bank
            self.exam = exam
        }
    }

    public struct Question: Equatable, Sendable, Identifiable {
        public let id: String
        /// How many of the notes were made from it.
        public let notes: Int
        /// The one most of these notes are in.
        public let system: MedicalSystem?

        public init(id: String, notes: Int, system: MedicalSystem? = nil) {
            self.id = id
            self.notes = notes
            self.system = system
        }
    }

    /// In each group, the question that most of the notes were made from first.
    public private(set) var groups: [Group: [Question]] = [:]

    public init() {}

    /// The questions of the `chosen` notes. `onlyStarted` leaves out those of
    /// which no card was ever seen.
    public init(_ data: StudyData, notes chosen: Set<NoteID>, onlyStarted: Bool = false) {
        var sorter = MedicalSorter()
        let meanings = data.tags.map { sorter.read($0) }
        let named = data.tags.map(Self.named(by:))
        let started = Set(data.cards.lazy.filter(\.isStarted).map(\.note))
        var votes: [Named: [MedicalSystem?]] = [:]
        for (index, note) in data.notes.enumerated() where chosen.contains(note.id) {
            guard !onlyStarted || started.contains(index) else { continue }
            let questions = Set(note.tags.compactMap { named[$0] })
            guard !questions.isEmpty else { continue }
            let system = sorter.sort(note.tags.lazy.compactMap { meanings[$0] }, deckName: nil).systems.first
            for question in questions { votes[question, default: []].append(system) }
        }
        var groups: [Group: [Question]] = [:]
        for (named, systems) in votes {
            let system = MedicalSystem.mostCommon(in: systems.compactMap(\.self))
            groups[named.group, default: []].append(Question(id: named.id, notes: systems.count, system: system))
        }
        self.groups = groups.mapValues { questions in
            questions.sorted {
                $0.notes != $1.notes ? $0.notes > $1.notes : $0.id.localizedStandardCompare($1.id) == .orderedAscending
            }
        }
    }

    /// The question of one group that a tag stands for.
    private struct Named: Hashable {
        let group: Group
        let id: String
    }

    private static func named(by tag: String) -> Named? {
        for bank in [QuestionBank.uworld, .amboss] {
            if let id = bank.question(in: tag) {
                return Named(group: Group(bank: bank, exam: QuestionExam(tag: tag)), id: id)
            }
        }
        return nil
    }
}
