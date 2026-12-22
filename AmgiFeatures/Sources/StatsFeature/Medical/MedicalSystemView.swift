//
//  MedicalSystemView.swift
//  StatsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import BrowseFeature
import Dependencies
import StatsCharts
import SwiftUI
import Theme
import UI

/// One medical system: its cards, the ones made from question banks, and the
/// questions the user solved in it.
struct MedicalSystemView: View {
    let system: MedicalSystem
    let stats: SystemStats?
    let model: MedicalStatsModel

    @Dependency(\.cardClient) private var cardClient
    @Environment(\.palette) private var palette
    @State private var bankCards: [BankCards] = []

    private struct BankCards: Identifiable {
        let bank: QuestionBank
        let all: Int
        let started: Int

        var id: QuestionBank { bank }
    }

    private var search: String { model.search(system, track: model.track) }

    private var solved: [(bank: QuestionBank, question: String, answer: QuestionLog.Answer)] {
        QuestionBank.allCases.flatMap { bank in
            (model.log.answers[bank.rawValue] ?? [:])
                .filter { $0.value.system == system }
                .map { (bank: bank, question: $0.key, answer: $0.value) }
        }
        .sorted { ($1.answer.date, $0.question) < ($0.answer.date, $1.question) }
    }

    var body: some View {
        List {
            if let stats {
                Section(L("Cards")) {
                    number(L("Cards"), stats.cards)
                    number(L("Started"), stats.started)
                    number(L("Mature"), stats.mature)
                    number(L("Answers"), stats.answers)
                    if let accuracy = stats.accuracy {
                        LabeledContent(L("Accuracy")) { AccuracyLabel(accuracy: accuracy) }
                    }
                }
            }
            if !bankCards.isEmpty {
                Section(L("Cards from Question Banks")) {
                    ForEach(bankCards) { cards in
                        LabeledContent(cards.bank.rawValue, value: L("\(cards.started) of \(cards.all) started"))
                    }
                }
            }
            Section {
                NavigationLink {
                    BrowseView(title: system.title, scope: search)
                } label: {
                    Label(L("Show Notes"), systemImage: "magnifyingglass")
                }
            }
            if !solved.isEmpty {
                Section(L("Solved Questions")) {
                    ForEach(solved, id: \.question) { item in
                        LabeledContent {
                            Image(systemName: item.answer.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(item.answer.isCorrect ? palette.positive : palette.danger)
                                .accessibilityLabel(item.answer.isCorrect ? L("Correct") : L("Wrong"))
                        } label: {
                            Text(verbatim: "\(item.bank.rawValue) \(item.question)")
                            Text(item.answer.date, format: .dateTime.day().month().year())
                        }
                        .swipeActions {
                            Button(L("Delete"), systemImage: "trash", role: .destructive) {
                                Task { await model.removeQuestion(item.question, bank: item.bank) }
                            }
                        }
                    }
                }
            }
        }
        .amgiScreenBackground()
        .navigationTitle(system.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadBankCards() }
    }

    private func number(_ title: String, _ value: Int) -> some View {
        LabeledContent(title) { Text(value, format: .number).monospacedDigit() }
    }

    private func loadBankCards() async {
        var loaded: [BankCards] = []
        for bank in [QuestionBank.uworld, .amboss, .nbme] {
            let query = "\(search) \(bank.search)"
            guard let all = try? await cardClient.search(query), !all.isEmpty,
                  let started = try? await cardClient.search("\(query) -is:new") else { continue }
            loaded.append(BankCards(bank: bank, all: all.count, started: started.count))
        }
        if !Task.isCancelled { bankCards = loaded }
    }
}
