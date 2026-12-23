//
//  TodayCard.swift
//  StatsFeature
//

package import AnkiKit
import AppCore
import AppShared
import Dependencies
import Sharing
package import SwiftUI
import Theme
import UI

/// Today's session on the Study tab: the user says how long, and Amgi picks
/// the cards.
package struct TodayCard: View {
    @Bindable private var model: MedicalStatsModel
    private let onStart: (DeckID) -> Void

    @Dependency(\.collectionStore) private var store
    @Shared(.sessionMinutes) private var minutes
    @Shared(.highYieldExam) private var exam
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Asked for on top once the time was up.
    @State private var extraMinutes = 0
    @State private var isPreparing = false

    package init(model: MedicalStatsModel, onStart: @escaping (DeckID) -> Void) {
        self.model = model
        self.onStart = onStart
    }

    private struct Query: Hashable {
        let generation: Int
        let minutes: Int
        let exam: StepExam
    }

    package var body: some View {
        let query = Query(generation: store.generation, minutes: minutes + extraMinutes, exam: exam)
        // The stack is there without a card in it too, so the plan is made.
        VStack(spacing: 0) { content }
            .task(id: query) {
                await model.planToday(at: query.generation, minutes: query.minutes, exam: query.exam)
                if model.today?.minutesDone == 0 { extraMinutes = 0 }
            }
            .messageAlert(L("Something Went Wrong"), message: $model.errorMessage)
    }

    @ViewBuilder
    private var content: some View {
        let plan = model.today
        // With no cards to learn from there is nothing to plan.
        if plan.map({ !$0.cards.isEmpty || $0.minutesDone > 0 }) ?? true {
            AmgiCard {
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    header
                    if let plan {
                        if plan.minutesDone > 0 { progress(plan) }
                        if plan.cards.isEmpty { more } else { session(plan) }
                    } else {
                        ProgressView(L("Choosing your cards...")).frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.bottom, AmgiSpacing.lg)
        }
    }

    private var header: some View {
        HStack(spacing: AmgiSpacing.sm) {
            AmgiIconView(.target)
            Text("Your Session", bundle: .module)
                .amgiFont(.sectionHeading)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Picker(L("Minutes a day"), selection: Binding($minutes)) {
                ForEach(SessionMinutes.choices, id: \.self) { Text("\($0) min", bundle: .module).tag($0) }
            }
            .pickerStyle(.menu)
        }
    }

    private func progress(_ plan: TodayPlan) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            ThickProgressBar(fraction: Double(plan.minutesDone) / Double(minutes + extraMinutes))
            Text("\(plan.minutesDone) of \(minutes + extraMinutes) minutes done today", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var more: some View {
        Button(L("\(minutes) More Minutes")) { extraMinutes += minutes }
            .buttonStyle(AmgiSecondaryButtonStyle())
    }

    @ViewBuilder
    private func session(_ plan: TodayPlan) -> some View {
        let columns = [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 130), spacing: AmgiSpacing.sm)]
        LazyVGrid(columns: columns, spacing: AmgiSpacing.sm) {
            ForEach(TodayPlan.Part.allCases, id: \.self) { part in
                if let count = plan.counts[part] { tile(part, count: count) }
            }
        }
        let suspended = plan.cards.count(where: \.isSuspended)
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            if suspended > 0 {
                Text("\(suspended) of them are suspended: they come back to your reviews for good.", bundle: .module)
            }
            if plan.forgottenLeft > 0 {
                Text("\(plan.forgottenLeft) more forgotten cards come in your next sessions.", bundle: .module)
            }
            if plan.waiting > 0 {
                Text("\(plan.waiting) due cards can wait: RWKV is sure that you know them.", bundle: .module)
            }
        }
        .amgiFont(.caption)
        .foregroundStyle(palette.textSecondary)
        StudyButton(title: plan.minutesDone > 0 ? L("Continue") : L("Start"), isDisabled: isPreparing) {
            Task { await start(plan) }
        }
    }

    private func start(_ plan: TodayPlan) async {
        isPreparing = true
        defer { isPreparing = false }
        if let deck = await model.prepareToStudy(plan.cards, deckName: L("Your Session")) { onStart(deck) }
    }

    private func tile(_ part: TodayPlan.Part, count: Int) -> some View {
        let (title, icon, color): (String, AmgiIcon, Color) = switch part {
        case .due: (L("Due"), .reviews, palette.fill(.positive))
        case .forgotten: (L("Forgotten"), .curve, palette.fill(.warning))
        case .missed: (L("From missed questions"), .forgotten, palette.fill(.danger))
        case .new: (L("New, high yield"), .star, palette.fill(.info))
        }
        return StatTile(count.formatted(), title, icon: icon, color: color)
    }
}
