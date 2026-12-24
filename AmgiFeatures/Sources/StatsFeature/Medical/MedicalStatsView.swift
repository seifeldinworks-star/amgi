//
//  MedicalStatsView.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import BrowseFeature
import Dependencies
import StatsCharts
import SwiftUI
import Theme
import UI

/// What to improve, how each medical system goes, and the question banks.
struct MedicalStatsView: View {
    @Bindable var model: MedicalStatsModel

    enum Page: CaseIterable { case improve, systems, questions }

    @Dependency(\.collectionStore) private var store
    @Environment(\.palette) private var palette
    @State private var page = Page.improve
    @State private var isAddingQuestions = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                Picker(L("Show"), selection: $page) {
                    Text("Improve", bundle: .module).tag(Page.improve)
                    Text("Systems", bundle: .module).tag(Page.systems)
                    Text("Questions", bundle: .module).tag(Page.questions)
                }
                .pickerStyle(.segmented)
                filters
                if let report = model.report {
                    switch page {
                    case .improve: ImprovePage(report: report, model: model)
                    case .systems: SystemsPage(report: report, model: model)
                    case .questions: QuestionsPage(report: report, model: model) { isAddingQuestions = true }
                    }
                } else if model.isLoading {
                    ProgressView(L("Sorting your cards...")).frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(AmgiSpacing.lg)
        }
        .background(palette.background)
        .navigationTitle(L("Medical Systems"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Add Questions"), systemImage: "plus") { isAddingQuestions = true }
            }
        }
        .task(id: model.query(at: store.generation)) { await model.load(model.query(at: store.generation)) }
        .task { await model.loadLog() }
        .sheet(isPresented: $isAddingQuestions) {
            AddQuestionsSheet {
                await model.loadLog()
                page = .questions
            }
        }
        .messageAlert(L("Something Went Wrong"), message: $model.errorMessage)
    }

    private var filters: some View {
        HStack(spacing: AmgiSpacing.md) {
            Picker(L("Studied for"), selection: $model.track) {
                Text("All Medicine", bundle: .module).tag(MedicalTrack?.none)
                ForEach(MedicalTrack.allCases) { Text($0.title).tag(Optional($0)) }
            }
            Picker(L("Time period"), selection: $model.period) {
                ForEach(StatsPeriod.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Spacer(minLength: 0)
            if model.isLoading, model.report != nil { ProgressView() }
        }
        .pickerStyle(.menu)
    }
}

// MARK: - Improve

private struct ImprovePage: View {
    let report: StudyReport
    let model: MedicalStatsModel

    @Environment(\.palette) private var palette

    var body: some View {
        let systems = report.weakestSystems.prefix(3)
        let topics = report.weakestTopics(limit: 8)
        let fading = report.fading(name: L("Fading Cards"))
        let hard = report.hard(name: L("Cards You Keep Forgetting"))
        let missed = report.missed(in: model.log)

        OverviewCard(tally: report.all.tally)

        WeakSystems(systems: Array(systems), report: report, model: model)
        WeakTopics(topics: topics, report: report, model: model)
        if systems.isEmpty, topics.isEmpty {
            Text(
                report.all.tally.isJudged
                    ? L("Nothing stands out. You remember most of what comes back.")
                    : L("Weak spots show up after about 20 cards have come back to you in this period.")
            )
            .foregroundStyle(palette.textSecondary)
        }
        if !fading.cards.isEmpty || !hard.cards.isEmpty || !missed.isEmpty {
            StatsSection(L("Worth Another Look"), source: source) {
                if !fading.cards.isEmpty {
                    row(fading, icon: .curve, detail: fadingDetail(fading.tally))
                }
                if !hard.cards.isEmpty {
                    row(
                        hard, icon: .leech,
                        detail: L("\(hard.tally.cards) cards, each forgotten at least \(StudyTally.lapsesOfHardCard) times")
                    )
                }
                if !missed.isEmpty {
                    row(
                        missedGroup(missed), icon: .forgotten,
                        detail: L("\(missed.count) questions you got wrong and would not know yet")
                    )
                }
            }
        }
        UnseenTopics(report: report, model: model)
        EngineDuelLink(model: model)
        MemoryTrialLink(digest: report.digest)
        Explanation()
    }

    private var source: [String] {
        let chance = StudyTally.fadingRecall.formatted(.percent)
        return [
            model.usesRwkv
                ? L("Fading cards: RWKV, which predicts your memory better than FSRS, gives you less than a \(chance) chance to know them today.")
                : L("Fading cards: the memory model of Anki, FSRS, gives you less than a \(chance) chance to know them today."),
            L("Cards you keep forgetting: you answered Again on them at least \(StudyTally.lapsesOfHardCard) times after you had learned them."),
            L("Cards of missed questions: you added these questions as wrong. AnKing tags cards with the numbers of the UWorld and AMBOSS questions they help with, and that is how Ranvier finds them."),
        ]
    }

    private func fadingDetail(_ tally: StudyTally) -> String {
        tally.paused > 0
            ? L("\(tally.cards) learned cards, \(tally.paused) of them suspended, so they do not come back")
            : L("\(tally.cards) learned cards you have probably forgotten or are about to")
    }

    private func missedGroup(_ missed: [StudyReport.Question]) -> StudyGroup {
        var seen: Set<Int> = []
        return report.group(
            id: "missed", name: L("Cards of Missed Questions"),
            cards: missed.flatMap(\.cards).filter { seen.insert($0).inserted }
        )
    }

    private func row(_ group: StudyGroup, icon: AmgiIcon, detail: String) -> some View {
        NavigationLink {
            StudyGroupView(group: group, report: report, model: model)
        } label: {
            HStack(spacing: AmgiSpacing.md) {
                AmgiIconView(icon, size: 40).dynamicTypeSize(...DynamicTypeSize.xLarge)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(group.name).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                    Text(detail).amgiFont(.caption).foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Chevron()
            }
            .padding(AmgiSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressScale)
    }
}

/// The three numbers that sum up a group of cards.
struct OverviewCard: View {
    let tally: StudyTally

    @Environment(\.palette) private var palette

    var body: some View {
        AmgiCard(cornerRadius: AmgiRadius.inset) {
            HStack(alignment: .top, spacing: AmgiSpacing.md) {
                number(L("Remembered"), tally.retention, detail: L("\(tally.tests) answers"))
                number(L("Known Now"), tally.recall, detail: L("of started cards"))
                number(
                    L("Started"), tally.cards > 0 ? Double(tally.started) / Double(tally.cards) : nil,
                    detail: L("\(tally.started) of \(tally.cards)"), isGrade: false
                )
            }
        }
    }

    private func number(_ title: String, _ value: Double?, detail: String, isGrade: Bool = true) -> some View {
        VStack(spacing: AmgiSpacing.xs) {
            ProgressRing(
                fraction: value ?? 0,
                color: isGrade ? palette.gradeFill(value ?? 0) : palette.fill(.info),
                lineWidth: 8
            ) {
                PercentLabel(value: value, scale: isGrade ? .cards : nil, font: .bodyEmphasis)
                    .minimumScaleFactor(0.5)
                    .padding(AmgiSpacing.sm)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 88)
            Text(title).amgiFont(.captionBold).multilineTextAlignment(.center)
            Text(detail).amgiFont(.micro).foregroundStyle(palette.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct Explanation: View {
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("Remembered is how often you still knew a card when it came back at least a day later. Known Now is the chance that you would know your started cards today.", bundle: .module)
            Text("Systems and topics are read from the AnKing tags, the deck names and the tags you give your own notes. A card counts in every system it serves.", bundle: .module)
        }
        .amgiFont(.caption)
        .foregroundStyle(palette.textSecondary)
    }
}

// MARK: - Systems

private struct SystemsPage: View {
    let report: StudyReport
    let model: MedicalStatsModel

    var body: some View {
        SystemsRadar(report: report)
        section(L("Systems"), .organ)
        section(L("Subjects"), .subject)
        let other = report.topics.filter { $0.systems.isEmpty }
        if !other.isEmpty {
            StatsSection(L("Other Decks")) {
                ForEach(other.sorted { $1.tally.cards < $0.tally.cards }) {
                    TopicLink(topic: $0, report: report, model: model)
                }
            }
        }
        Explanation()
    }

    @ViewBuilder
    private func section(_ title: String, _ kind: MedicalSystem.Kind) -> some View {
        let systems = MedicalSystem.allCases.filter { $0.kind == kind && report.systems[$0]?.cards.isEmpty == false }
        if !systems.isEmpty {
            StatsSection(title) {
                ForEach(systems) { system in
                    if let group = report.systems[system] {
                        SystemLink(system: system, group: group, report: report, model: model)
                    }
                }
            }
        }
    }
}

// MARK: - Questions

private struct QuestionsPage: View {
    let report: StudyReport
    let model: MedicalStatsModel
    let onAdd: () -> Void

    @Environment(\.palette) private var palette
    @State private var isListing = false

    var body: some View {
        let solved = model.log.solved
        let score = solved.score
        if solved.isEmpty {
            ContentUnavailableView {
                Label(L("No Questions Yet"), systemImage: "checklist")
            } description: {
                Text("Paste the numbers of the UWorld or AMBOSS questions you solved. Ranvier finds their cards and shows how each system goes.", bundle: .module)
            } actions: {
                Button(L("Add Questions"), action: onAdd).buttonStyle(AmgiPrimaryButtonStyle())
            }
        } else {
            AmgiCard(cornerRadius: AmgiRadius.inset) {
                ChartFooter(items: [
                    (L("Solved"), score.solved.formatted()),
                    (L("Correct"), score.correct.formatted()),
                    (L("Accuracy"), (score.accuracy ?? 0).formatted(.percent.precision(.fractionLength(0)))),
                ])
            }
            StatsSection(L("Solved by System")) {
                ForEach(MedicalSystem.allCases) { system in
                    let score = solved.filter { report.systems(of: $0).contains(system) }.score
                    if score.solved > 0 { link(system, score: score) }
                }
                let unsorted = solved.count { report.systems(of: $0).isEmpty }
                if unsorted > 0 {
                    LabeledContent(L("Not Sorted"), value: L("\(unsorted) questions"))
                        .foregroundStyle(palette.textSecondary)
                        .padding(AmgiSpacing.md)
                }
            }
        }
        if !report.questions.isEmpty {
            Button { isListing = true } label: {
                Label(L("Questions to Solve Next"), systemImage: "list.number").frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiSecondaryButtonStyle())
            .sheet(isPresented: $isListing) { QuestionListSheet(search: "", onlyStarted: true) }
        }
        BankSection(questions: report.questions, banks: report.banks)
    }

    @ViewBuilder
    private func link(_ system: MedicalSystem, score: QuestionLog.Score) -> some View {
        if let group = report.systems[system] {
            NavigationLink {
                StudyGroupView(group: group, system: system, report: report, model: model)
            } label: {
                SystemRow(
                    system: system, share: score.accuracy ?? 0,
                    caption: L("\(score.correct) of \(score.solved) correct"),
                    grade: PercentLabel(value: score.accuracy, scale: .questions)
                )
            }
            .buttonStyle(.pressScale)
        }
    }
}

/// How far the cards made from each question bank are.
struct BankSection: View {
    let questions: [StudyReport.Question]
    let banks: [QuestionBank: StudyGroup]

    @Environment(\.palette) private var palette

    var body: some View {
        let shown = [QuestionBank.uworld, .amboss, .nbme].filter { banks[$0] != nil }
        if !shown.isEmpty {
            StatsSection(L("Cards from Question Banks")) {
                ForEach(shown) { bank in
                    let asked = questions.filter { $0.question.bank == bank }
                    let tally = banks[bank]?.tally ?? StudyTally()
                    let share = tally.cards > 0 ? Double(tally.started) / Double(tally.cards) : 0
                    HStack(spacing: AmgiSpacing.md) {
                        ProgressRing(fraction: share, color: palette.fill(.accent), lineWidth: 6) {
                            Text(share, format: .percent.precision(.fractionLength(0)))
                                .amgiFont(.micro)
                                .accessibilityHidden(true)
                        }
                        .frame(width: 52, height: 52)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                            Text(bank.rawValue).amgiFont(.bodyEmphasis)
                            Text(L("\(tally.started) of \(tally.cards) cards started"))
                                .amgiFont(.caption).foregroundStyle(palette.textSecondary)
                            if !asked.isEmpty {
                                Text(L("\(asked.count(where: { $0.tally.started > 0 })) of \(asked.count) questions touched, \(asked.count(where: \.isReady)) ready"))
                                    .amgiFont(.caption).foregroundStyle(palette.textSecondary)
                            }
                        }
                        Spacer(minLength: 0)
                        PercentLabel(value: tally.retention, scale: .cards)
                    }
                    .padding(AmgiSpacing.md)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("A question is ready when you would know at least 80% of its cards today.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }
}
