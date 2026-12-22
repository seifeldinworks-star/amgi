//
//  MedicalStatsView.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import Dependencies
import StatsCharts
import SwiftUI
import Theme
import UI

/// Cards and question bank questions by medical system.
struct MedicalStatsView: View {
    @Bindable var model: MedicalStatsModel

    enum Page: CaseIterable { case cards, questions }

    @Dependency(\.collectionStore) private var store
    @Environment(\.palette) private var palette
    @State private var page = Page.cards
    @State private var isAddingQuestions = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                Picker(L("Show"), selection: $page) {
                    Text("Cards", bundle: .module).tag(Page.cards)
                    Text("Questions", bundle: .module).tag(Page.questions)
                }
                .pickerStyle(.segmented)
                switch page {
                case .cards: cards
                case .questions: questions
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
        .alert(L("Something Went Wrong"), isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Cards

    @ViewBuilder
    private var cards: some View {
        HStack(spacing: AmgiSpacing.md) {
            Picker(L("Studied for"), selection: $model.track) {
                Text("All Medicine", bundle: .module).tag(MedicalTrack?.none)
                ForEach(MedicalTrack.allCases) { Text($0.title).tag(Optional($0)) }
            }
            Picker(L("Time period"), selection: $model.period) {
                ForEach(StatsPeriod.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Spacer(minLength: 0)
            if model.isLoading { ProgressView() }
        }
        .pickerStyle(.menu)

        if !model.weakest.isEmpty, !model.isLoading {
            section(L("Needs Work")) {
                ForEach(model.weakest) { cardRow($0) }
            }
        }
        section(L("Systems")) {
            ForEach(model.rows.filter { $0.system.kind == .organ }) { cardRow($0) }
        }
        section(L("Subjects")) {
            ForEach(model.rows.filter { $0.system.kind == .subject }) { cardRow($0) }
        }
        Text("Read from the AnKing tags, the deck names and the tags you give your own notes. A card can count in several systems.", bundle: .module)
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
    }

    private func cardRow(_ stats: SystemStats) -> some View {
        NavigationLink {
            MedicalSystemView(system: stats.system, stats: stats, model: model)
        } label: {
            SystemRow(
                system: stats.system,
                share: stats.cards > 0 ? Double(stats.started) / Double(stats.cards) : 0,
                caption: L("\(stats.started) of \(stats.cards) cards started"),
                accuracy: stats.accuracy
            )
        }
        .buttonStyle(.pressScale)
    }

    // MARK: - Questions

    @ViewBuilder
    private var questions: some View {
        let scores = model.log.scores()
        let solved = scores.values.map(\.solved).reduce(0, +)
        if solved == 0 {
            ContentUnavailableView {
                Label(L("No Questions Yet"), systemImage: "checklist")
            } description: {
                Text("Paste the numbers of the UWorld or AMBOSS questions you solved. Amgi finds their cards and shows how each system goes.", bundle: .module)
            } actions: {
                Button(L("Add Questions")) { isAddingQuestions = true }
                    .buttonStyle(AmgiPrimaryButtonStyle())
            }
            .padding(.top, AmgiSpacing.xxl)
        } else {
            let correct = scores.values.map(\.correct).reduce(0, +)
            AmgiCard(cornerRadius: AmgiRadius.inset) {
                ChartFooter(items: [
                    (L("Solved"), solved.formatted()),
                    (L("Correct"), correct.formatted()),
                    (L("Accuracy"), (Double(correct) / Double(solved)).formatted(.percent.precision(.fractionLength(0)))),
                ])
            }
            section(L("By System")) {
                ForEach(MedicalSystem.allCases.filter { scores[$0] != nil }) { system in
                    questionRow(system, score: scores[system] ?? .init())
                }
                if let unsorted = scores[nil] {
                    LabeledContent(L("Not Sorted"), value: L("\(unsorted.solved) questions"))
                        .foregroundStyle(palette.textSecondary)
                        .padding(AmgiSpacing.md)
                }
            }
        }
    }

    private func questionRow(_ system: MedicalSystem, score: QuestionLog.Score) -> some View {
        NavigationLink {
            MedicalSystemView(system: system, stats: model.rows.first { $0.system == system }, model: model)
        } label: {
            SystemRow(
                system: system, share: score.accuracy ?? 0,
                caption: L("\(score.correct) of \(score.solved) correct"), accuracy: score.accuracy
            )
        }
        .buttonStyle(.pressScale)
    }

    private func section(_ title: String, @ViewBuilder rows: @escaping () -> some View) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(title)
                .amgiFont(.captionBold)
                .textCase(.uppercase)
                .foregroundStyle(palette.textSecondary)
            AmgiCard(cornerRadius: AmgiRadius.inset, contentInsets: EdgeInsets()) {
                VStack(spacing: 0) { rows() }
            }
        }
    }
}

/// One system: its picture, how far it is, and how often the answer was right.
private struct SystemRow: View {
    let system: MedicalSystem
    let share: Double
    let caption: String
    let accuracy: Double?

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            SystemIcon(system: system)
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text(system.title)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                ProgressView(value: min(1, max(0, share)))
                    .tint(system.color(in: palette))
                Text(caption).amgiFont(.caption).foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 0)
            AccuracyLabel(accuracy: accuracy)
        }
        .padding(AmgiSpacing.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct AccuracyLabel: View {
    let accuracy: Double?

    @Environment(\.palette) private var palette

    var body: some View {
        // As shown, so that equal numbers have equal colours.
        if let accuracy = accuracy.map({ ($0 * 100).rounded() / 100 }) {
            Text(accuracy, format: .percent.precision(.fractionLength(0)))
                .amgiFont(.bodyEmphasis)
                .monospacedDigit()
                .foregroundStyle(accuracy >= 0.85 ? palette.positive : accuracy >= 0.7 ? palette.warning : palette.danger)
                .accessibilityLabel(L("Accuracy"))
                .accessibilityValue(accuracy.formatted(.percent.precision(.fractionLength(0))))
        }
    }
}

struct SystemIcon: View {
    let system: MedicalSystem

    @Environment(\.palette) private var palette

    var body: some View {
        let color = system.color(in: palette)
        Image(systemName: system.symbol)
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.label(on: color))
            .frame(width: 40, height: 40)
            .background(color, in: RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension MedicalSystem {
    func color(in palette: Palette) -> Color {
        palette.deckColor(Self.allCases.firstIndex(of: self) ?? 0) ?? palette.fill(.accent)
    }
}
