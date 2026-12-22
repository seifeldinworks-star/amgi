//
//  QuestionListModel.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation

/// The question bank questions behind some cards, in portions that fit into a
/// test there.
@Observable
@MainActor
final class QuestionListModel {
    enum State: Equatable { case loading, failed(String), loaded }

    static let portions = [10, 20, 40, Int.max]

    var bank = QuestionBank.uworld
    /// Nil stands for tags that name none.
    var exam: QuestionExam? = .step1
    /// UWorld takes 40 questions into one test.
    var portion = 40
    var onlyStarted: Bool
    var hidesDone = true

    private(set) var state = State.loading
    private(set) var list = QuestionList()
    private(set) var log = QuestionLog()
    /// What was copied last.
    private(set) var copied: [String] = []
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.questionLogClient) private var questionLogClient
    @ObservationIgnored private let search: String
    @ObservationIgnored private var source: (data: StudyData, notes: Set<NoteID>)?

    /// - Parameter search: finds the notes the cards belong to.
    init(search: String, onlyStarted: Bool = false) {
        self.search = search
        self.onlyStarted = onlyStarted
    }

    // MARK: - Loading

    func load() async {
        state = .loading
        do {
            let notes = Set(try await noteClient.search(search, nil))
            source = (try await statsClient.studyData(), notes)
            log = try await questionLogClient.load()
            await count()
            state = .loaded
        } catch {
            if !Task.isCancelled { state = .failed(error.localizedDescription) }
        }
    }

    /// Counts again what is loaded. Does nothing before that.
    func count() async {
        guard let source else { return }
        let asked = onlyStarted
        let counted = await Self.list(source.data, notes: source.notes, onlyStarted: asked)
        if asked == onlyStarted { list = counted }
    }

    @concurrent
    private static func list(_ data: StudyData, notes: Set<NoteID>, onlyStarted: Bool) async -> QuestionList {
        QuestionList(data, notes: notes, onlyStarted: onlyStarted)
    }

    // MARK: - What is shown

    var banks: [QuestionBank] {
        QuestionBank.allCases.filter { bank in list.groups.keys.contains { $0.bank == bank } }
    }

    /// The exams of the shown bank.
    var exams: [QuestionExam?] {
        (QuestionExam.allCases.map(Optional.some) + [nil]).filter { list.groups[.init(bank: shownBank, exam: $0)] != nil }
    }

    /// The chosen bank and exam, or the first ones that have questions.
    var shownBank: QuestionBank { banks.contains(bank) ? bank : banks.first ?? bank }
    var shownExam: QuestionExam? { exams.contains(exam) ? exam : exams.first ?? nil }

    var questions: [QuestionList.Question] { list.groups[.init(bank: shownBank, exam: shownExam)] ?? [] }

    /// Those the user has not done.
    var remaining: [QuestionList.Question] {
        questions.filter { !log.isDone(bank: shownBank, question: $0.id) }
    }

    /// The next portion.
    var next: [String] { (hidesDone ? remaining : questions).prefix(portion).map(\.id) }

    /// How many of the questions left are in each system, the most first.
    var systems: [(system: MedicalSystem, count: Int)] {
        Dictionary(grouping: remaining.compactMap(\.system), by: \.self)
            .map { (system: $0.key, count: $0.value.count) }
            .sorted { ($1.count, $0.system.rawValue) < ($0.count, $1.system.rawValue) }
    }

    /// Questions of the bank that were marked as done without a result.
    var markedCount: Int { log.done[shownBank.rawValue]?.count ?? 0 }

    // MARK: - Doing them

    var isCopied: Bool { !copied.isEmpty && copied == next }

    /// The text for the question bank.
    func copy() -> String {
        copied = next
        return copied.joined(separator: ",")
    }

    func markDone() async {
        let done = next, bank = shownBank
        await change { $0.markDone(done, bank: bank) }
    }

    func forgetDone() async {
        let bank = shownBank
        await change { $0.forgetDone(bank: bank) }
    }

    private func change(_ work: (inout QuestionLog) -> Void) async {
        do {
            // Read again: a sync may have brought new answers since.
            var changed = try await questionLogClient.load()
            work(&changed)
            try await questionLogClient.save(changed)
            log = changed
            copied = []
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
