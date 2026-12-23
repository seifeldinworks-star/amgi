//
//  StudyGroupView.swift
//  StatsFeature
//

import AnkiKit
import AppCore
import AppShared
import BrowseFeature
import Charts
import Dependencies
import ReviewFeature
import Sharing
import SwiftUI
import Theme
import UI

/// One system, topic or other group of cards: how it goes, what to do about
/// it, and for a system its topics and questions.
struct StudyGroupView: View {
    let system: MedicalSystem?
    let model: MedicalStatsModel

    @Dependency(\.collectionStore) private var store
    @Environment(\.palette) private var palette
    /// Counted again when the user comes back from studying.
    @State private var group: StudyGroup
    @State private var report: StudyReport

    init(group: StudyGroup, system: MedicalSystem? = nil, report: StudyReport, model: MedicalStatsModel) {
        self.system = system
        self.model = model
        _group = State(initialValue: group)
        _report = State(initialValue: report)
    }

    private var title: String { system?.title ?? group.name }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                OverviewCard(tally: group.tally)
                StudyButtons(title: title, group: group, report: report, model: model)
                HistoryCard(moments: report.history(of: group.cards))
                numbers
                if let system { parts(of: system) }
            }
            .padding(AmgiSpacing.lg)
        }
        .background(palette.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.generation) { await refresh() }
    }

    private func refresh() async {
        await model.load(model.query(at: store.generation))
        guard let fresh = model.report else { return }
        group = fresh.recounted(group, from: report)
        report = fresh
    }

    private var numbers: some View {
        let tally = group.tally
        return StatsSection(L("Cards")) {
            VStack(spacing: AmgiSpacing.md) {
                number(L("Cards"), tally.cards)
                number(L("Started"), tally.started)
                if tally.step1.cards > 0 {
                    LabeledContent(
                        L("High yield for Step 1, started"), value: L("\(tally.step1.started) of \(tally.step1.cards)")
                    )
                }
                if tally.step2.cards > 0 {
                    LabeledContent(
                        L("In Step 2 practice exams, started"), value: L("\(tally.step2.started) of \(tally.step2.cards)")
                    )
                }
                if tally.step3.cards > 0 {
                    LabeledContent(
                        L("In Step 3 practice exams, started"), value: L("\(tally.step3.started) of \(tally.step3.cards)")
                    )
                }
                number(L("Mature"), tally.mature)
                number(L("Due now"), tally.due)
                if tally.paused > 0 { number(L("Learned but suspended"), tally.paused) }
                if tally.hard > 0 {
                    number(L("Forgotten \(StudyTally.lapsesOfHardCard) times or more"), tally.hard)
                }
                if let seconds = tally.secondsPerAnswer {
                    LabeledContent(L("Time per answer"), value: L("\(Int(seconds.rounded())) s"))
                }
            }
            .monospacedDigit()
            .padding(AmgiSpacing.md)
        }
    }

    private func number(_ title: String, _ value: Int) -> some View {
        LabeledContent(title) { Text(value, format: .number) }
    }

    // MARK: - Parts of a system

    @ViewBuilder
    private func parts(of system: MedicalSystem) -> some View {
        let weak = report.weakestTopics(in: system, limit: 5)
        let topics = report.topics.filter { $0.systems.contains(system) }
        WeakTopics(topics: weak, report: report, model: model, place: system)
        UnseenTopics(report: report, model: model, place: system)
        if !topics.isEmpty {
            StatsSection(L("Topics")) {
                NavigationLink {
                    TopicsView(system: system, topics: topics, report: report, model: model)
                } label: {
                    HStack {
                        Text(L("All \(topics.count) topics")).foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 0)
                        Chevron()
                    }
                    .padding(AmgiSpacing.md)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressScale)
            }
        }
        BankSection(
            questions: report.questions.filter { $0.systems.contains(system) }, banks: report.banks(in: system)
        )
        SolvedQuestions(system: system, report: report, model: model)
    }
}

// MARK: - Studying

private struct StudyButtons: View {
    let title: String
    let group: StudyGroup
    let report: StudyReport
    let model: MedicalStatsModel

    @Dependency(\.collectionStore) private var store
    @Shared(.highYieldExam) private var exam
    @State private var chosen: [StudyData.Card] = []
    @State private var isAsking = false
    @State private var isPreparing = false
    @State private var studied: DeckID?

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Button {
                chosen = report.cardsToStudy(group.cards, for: exam)
                isAsking = true
            } label: {
                Label(L("Study"), systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiPrimaryButtonStyle())
            .disabled(isPreparing)
            .confirmationDialog(L("Study \(chosen.count) Cards"), isPresented: $isAsking, titleVisibility: .visible) {
                Button(L("Study")) { Task { await study() } }
            } message: {
                let suspended = chosen.count(where: \.isSuspended)
                Text(
                    suspended > 0
                        ? L("The ones you need most, high yield first. \(suspended) of them are suspended: they come back to your reviews for good.")
                        : L("The ones you need most, high yield first. Your answers count as normal reviews.")
                )
            }
            NavigationLink {
                BrowseView(title: title, scope: report.search(of: group.cards))
            } label: {
                Label(L("Show Notes"), systemImage: "magnifyingglass").frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiSecondaryButtonStyle())
        }
        .fullScreenCover(item: $studied) { deck in
            ReviewView(deckId: deck) {
                studied = nil
                store.invalidateAll()
            }
        }
    }

    private func study() async {
        isPreparing = true
        defer { isPreparing = false }
        studied = await model.prepareToStudy(chosen, deckName: L("Focus Study"))
    }
}

// MARK: - History

private struct HistoryCard: View {
    let moments: [StudyReport.Moment]

    @Environment(\.palette) private var palette

    /// Months alone repeat after a year.
    private var labels: Date.FormatStyle {
        (moments.first?.daysAgo ?? 0) > 300 ? .dateTime.month().year() : .dateTime.day().month()
    }

    private func date(_ moment: StudyReport.Moment) -> Date {
        .now.addingTimeInterval(Double(-moment.daysAgo) * 86400)
    }

    var body: some View {
        if moments.count > 1 {
            StatsSection(L("Remembered Over Time")) {
                Chart(moments) { moment in
                    LineMark(x: .value(L("Days"), date(moment)), y: .value(L("Remembered"), moment.retention * 100))
                    PointMark(x: .value(L("Days"), date(moment)), y: .value(L("Remembered"), moment.retention * 100))
                        .accessibilityLabel(L("\(moment.daysAgo) days ago"))
                        .accessibilityValue(moment.retention.formatted(.percent.precision(.fractionLength(0))))
                }
                .foregroundStyle(palette.fill(.accent))
                .chartYScale(domain: 0...100)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) {
                        AxisGridLine()
                        AxisValueLabel(format: labels)
                    }
                }
                .frame(height: 160)
                .padding(AmgiSpacing.md)
            }
        }
    }
}

// MARK: - Topics

private struct TopicsView: View {
    let system: MedicalSystem
    let topics: [StudyGroup]
    let report: StudyReport
    let model: MedicalStatsModel

    @Environment(\.palette) private var palette
    @State private var text = ""

    private var shown: [StudyGroup] {
        topics.filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(shown) { TopicLink(topic: $0, report: report, model: model, place: system) }
            }
        }
        .background(palette.background)
        .searchable(text: $text, prompt: Text("Search topics", bundle: .module))
        .navigationTitle(system.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Solved questions

private struct SolvedQuestions: View {
    let system: MedicalSystem
    let report: StudyReport
    let model: MedicalStatsModel

    @Environment(\.palette) private var palette

    var body: some View {
        let solved = model.log.solved.filter { report.systems(of: $0).contains(system) }
        if !solved.isEmpty {
            StatsSection(L("Solved Questions")) {
                ForEach(solved, id: \.question) { item in
                    LabeledContent {
                        Image(systemName: item.answer.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(item.answer.isCorrect ? palette.positive : palette.danger)
                            .accessibilityLabel(item.answer.isCorrect ? L("Correct") : L("Wrong"))
                        Menu {
                            Button(L("Delete"), systemImage: "trash", role: .destructive) {
                                Task { await model.removeQuestion(item.question, bank: item.bank) }
                            }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 32, height: 32).contentShape(Rectangle())
                        }
                        .accessibilityLabel(L("More"))
                    } label: {
                        Text(verbatim: "\(item.bank.rawValue) \(item.question)")
                        Text(item.answer.date, format: .dateTime.day().month().year())
                    }
                    .padding(.horizontal, AmgiSpacing.md)
                    .padding(.vertical, AmgiSpacing.sm)
                }
            }
        }
    }
}
