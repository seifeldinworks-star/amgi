//
//  ExamPlanSheet.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import SwiftUI
import Theme
import UI

/// From an exam date to the new cards of each day.
struct ExamPlanSheet: View {
    /// Runs after the plan changed.
    let onChange: () -> Void

    @State private var model = ExamPlanModel()
    @State private var isAskingToRemove = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            AmgiForm {
                Section {
                    TextField(L("Name, such as Step 1"), text: $model.name)
                    DatePicker(L("Exam date"), selection: $model.date, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                    Picker(L("Deck"), selection: $model.deckID) {
                        ForEach(model.decks) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.navigationLink)
                    Picker(L("Only reviews at the end"), selection: $model.reviewDays) {
                        ForEach(ExamPlan.reviewDayChoices, id: \.self) { Text("\($0) days", bundle: .module).tag($0) }
                    }
                }
                Section { result } footer: {
                    if let deck = model.deck, deck.suspended > 0 {
                        Text("\(deck.suspended) more new cards are suspended. They are not counted, because they never come up.", bundle: .module)
                    }
                }
                if model.hasPlan {
                    Section {
                        Button(L("Remove Exam Plan"), role: .destructive) { isAskingToRemove = true }
                            .confirmationDialog(
                                L("Remove this exam plan?"), isPresented: $isAskingToRemove, titleVisibility: .visible
                            ) {
                                Button(L("Remove Exam Plan"), role: .destructive) {
                                    model.remove()
                                    finish()
                                }
                            } message: {
                                Text("Your cards and daily limits stay as they are.", bundle: .module)
                            }
                    }
                }
            }
            .navigationTitle(L("Exam Plan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        model.save()
                        finish()
                    }
                    .disabled(model.plan == nil)
                }
            }
        }
        .task { await model.load() }
        .task(id: model.deckID) { await model.loadDeck() }
        .messageAlert(L("Something Went Wrong"), message: $model.errorMessage)
    }

    private func finish() {
        onChange()
        dismiss()
    }

    // MARK: - Result

    @ViewBuilder
    private var result: some View {
        if let pace = model.examPace, let deck = model.deck {
            HStack(spacing: AmgiSpacing.lg) {
                let seen = deck.cards > 0 ? Double(deck.cards - deck.newCards) / Double(deck.cards) : 0
                ProgressRing(fraction: seen, color: palette.fill(.positive), lineWidth: 10) {
                    VStack(spacing: 0) {
                        Text(seen, format: .percent.precision(.fractionLength(0)))
                            .amgiFont(.sectionHeading, .monospacedDigits)
                        Text("seen", bundle: .module).amgiFont(.micro).foregroundStyle(palette.textSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(AmgiSpacing.md)
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                    Text(pace.daysLeft < 0 ? L("Exam is over") : L("\(pace.daysLeft) days left")).amgiFont(.bodyEmphasis)
                    Text("\(deck.newCards) new cards to see", bundle: .module)
                    if deck.newCards > 0, let perDay = pace.perDay {
                        Text("\(perDay) new cards a day", bundle: .module)
                            .amgiFont(.sectionHeading)
                            .foregroundStyle(palette.accent)
                        if let minutes = model.minutes(perDay: perDay) { StudyTimeLabel(minutes: minutes) }
                    }
                }
                .amgiFont(.body)
            }
            .padding(.vertical, AmgiSpacing.xs)
            if pace.daysLeft >= 0 { advice(pace, deck) }
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func advice(_ pace: ExamPace, _ deck: ExamDeck) -> some View {
        if deck.newCards == 0 {
            Text("You have seen every card. Keep up with the reviews.", bundle: .module)
        } else if let perDay = pace.perDay {
            if deck.newLimit >= perDay {
                Label(
                    L("On track: this deck gives you \(deck.newLimit) new cards a day."),
                    systemImage: "checkmark.circle.fill"
                )
                .foregroundStyle(palette.positive)
            } else {
                Text(
                    pace.days(at: deck.newLimit).map {
                        L("This deck gives you \(deck.newLimit) new cards a day. That would take \($0) days.")
                    } ?? L("This deck gives you no new cards.")
                )
            }
            if deck.newLimit != perDay {
                Button {
                    Task { if await model.follow(perDay) { finish() } }
                } label: {
                    Text("Set \(perDay) New Cards a Day", bundle: .module).frame(maxWidth: .infinity)
                }
                .buttonStyle(AmgiPrimaryButtonStyle())
                .disabled(model.isSaving)
                Text("This changes the daily limit of the deck and, where it is lower, of its subdecks.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            if model.reviewLimitHoldsBack(perDay: perDay) {
                Text("The review limit of \(deck.reviewLimit) a day can hold new cards back. You can raise it in the deck options.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.warning)
            }
        } else {
            Text("There is no day left for new cards. Choose fewer review days, or keep to your reviews.", bundle: .module)
        }
    }
}

#if DEBUG
#Preview {
    withDependencies {
        $0.cardClient = .previewValue
        $0.deckClient = .previewValue
        $0.statsClient = .previewValue
    } operation: {
        ExamPlanSheet {}
    }
}
#endif
