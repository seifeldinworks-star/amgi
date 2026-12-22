//
//  DeckConfigSections.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import AnkiKit

// Section structs for the deck-options Form. Each is dedicated so SwiftUI can
// skip its body when its inputs don't change — e.g. tapping a Stepper in
// Daily Limits doesn't force the FSRS Weights TextField to re-evaluate.
// Bindings are scoped to exactly the @State each section reads/writes;
// everything else is `let`.

struct PresetSection: View {
    let presetOptions: [DeckConfigsForUpdate.ConfigWithExtra]
    let selectedPresetID: DeckConfigID
    let selectedPresetName: String
    let presetUseCount: Int
    let canDeletePreset: Bool
    let isPresetMutating: Bool
    let hasLoadedConfig: Bool
    let onSelect: (DeckConfig) -> Void
    let onAdd: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Section(L("Preset")) {
            LabeledContent(L("Preset")) {
                Menu {
                    Picker(L("Preset"), selection: Binding(
                        get: { selectedPresetID },
                        set: { newID in
                            guard newID != selectedPresetID,
                                  let target = presetOptions.first(where: { $0.config.id == newID })?.config
                            else { return }
                            onSelect(target)
                        }
                    )) {
                        ForEach(presetOptions, id: \.config.id) { option in
                            Text(option.config.name).tag(option.config.id)
                        }
                    }
                } label: {
                    HStack {
                        Text(selectedPresetName).foregroundStyle(palette.textPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .amgiFont(.micro)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .disabled(isPresetMutating || presetOptions.isEmpty)
            }

            LabeledContent(L("Used by")) {
                Text("\(presetUseCount) decks", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
            }

            Menu {
                Button { onAdd() } label: {
                    Label(L("Add Preset…"), systemImage: "plus")
                }
                Button { onRename() } label: {
                    Label(L("Rename Preset…"), systemImage: "pencil")
                }
                .disabled(!hasLoadedConfig)
                Button(role: .destructive) { onDelete() } label: {
                    Label(L("Delete Preset"), systemImage: "trash")
                }
                .disabled(!canDeletePreset)
            } label: {
                if isPresetMutating {
                    HStack { ProgressView().controlSize(.small); Text("Working…", bundle: .module) }
                } else {
                    Label(L("Manage Preset"), systemImage: "slider.horizontal.below.rectangle")
                }
            }
            .disabled(isPresetMutating)
        }
    }
}

struct DailyLimitsSection: View {
    @Binding var newLimit: ScopedValue<Int>
    @Binding var reviewLimit: ScopedValue<Int>
    @Binding var newCardsIgnoreReviewLimit: Bool
    @Binding var applyAllParentLimits: Bool
    let recommendedReviewLimit: Int?

    var body: some View {
        Section {
            limitRow(L("New cards/day"), limit: $newLimit)
            limitRow(L("Reviews/day"), limit: $reviewLimit)
            Toggle(L("New cards ignore review limit"), isOn: $newCardsIgnoreReviewLimit)
            Toggle(L("Apply all parent limits"), isOn: $applyAllParentLimits)
        } header: {
            Text("Daily Limits", bundle: .module)
        } footer: {
            if let recommendedReviewLimit {
                Text("With \(newLimit.value) new cards each day, the review limit should be at least \(recommendedReviewLimit).", bundle: .module)
            }
        }
    }

    private func limitRow(_ label: String, limit: Binding<ScopedValue<Int>>) -> some View {
        VStack(spacing: AmgiSpacing.sm) {
            NumberRow(label: label, value: limit.value, in: 0...9999)
            Picker(label, selection: limit.scope) {
                Text("Preset", bundle: .module).tag(ScopedValue<Int>.Scope.preset)
                Text("This deck", bundle: .module).tag(ScopedValue<Int>.Scope.deck)
                Text("Today only", bundle: .module).tag(ScopedValue<Int>.Scope.today)
            }
            .pickerStyle(.segmented)
        }
    }
}

struct NewCardsSection: View {
    let fsrsEnabled: Bool
    @Binding var learningStepsText: String
    @Binding var graduatingGoodDays: Int
    @Binding var graduatingEasyDays: Int

    var body: some View {
        Section(L("New Cards")) {
            LabeledContent(L("Learning steps")) {
                TextField("1m 10m", text: $learningStepsText)
                    .multilineTextAlignment(.trailing)
                    .amgiFont(.body, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            if !fsrsEnabled {
                NumberRow(label: L("Graduating interval (days)"), value: $graduatingGoodDays, in: 0...36500)
                NumberRow(label: L("Easy interval (days)"), value: $graduatingEasyDays, in: 0...36500)
            }
        }
    }
}

struct LapsesSection: View {
    let fsrsEnabled: Bool
    @Binding var relearningStepsText: String
    @Binding var minimumIntervalDays: Int
    @Binding var leechThreshold: Int
    @Binding var leechAction: LeechAction

    var body: some View {
        Section(L("Lapses")) {
            LabeledContent(L("Relearning steps")) {
                TextField("10m", text: $relearningStepsText)
                    .multilineTextAlignment(.trailing)
                    .amgiFont(.body, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            if !fsrsEnabled {
                NumberRow(label: L("Minimum interval (days)"), value: $minimumIntervalDays, in: 1...36500)
            }
            NumberRow(label: L("Leech threshold"), value: $leechThreshold, in: 1...9999)
            Picker(L("Leech action"), selection: $leechAction) {
                Text("Suspend card", bundle: .module).tag(LeechAction.suspend)
                Text("Tag only", bundle: .module).tag(LeechAction.tagOnly)
            }
        }
    }
}

struct OrderSection: View {
    @Binding var newCardInsertOrder: NewCardInsertOrder
    @Binding var newCardGatherPriority: NewCardGatherPriority
    @Binding var newCardSortOrder: NewCardSortOrder
    @Binding var newMix: ReviewMix
    @Binding var reviewOrder: ReviewCardOrder
    @Binding var interdayLearningMix: ReviewMix

    var body: some View {
        Section(L("Order")) {
            Picker(L("New card insert order"), selection: $newCardInsertOrder) {
                Text("Sequential (oldest first)", bundle: .module).tag(NewCardInsertOrder.due)
                Text("Random", bundle: .module).tag(NewCardInsertOrder.random)
            }
            Picker(L("New gather priority"), selection: $newCardGatherPriority) {
                Text("Deck", bundle: .module).tag(NewCardGatherPriority.deck)
                Text("Deck, then random notes", bundle: .module).tag(NewCardGatherPriority.deckThenRandomNotes)
                Text("Position — lowest first", bundle: .module).tag(NewCardGatherPriority.lowestPosition)
                Text("Position — highest first", bundle: .module).tag(NewCardGatherPriority.highestPosition)
                Text("Random notes", bundle: .module).tag(NewCardGatherPriority.randomNotes)
                Text("Random cards", bundle: .module).tag(NewCardGatherPriority.randomCards)
            }
            Picker(L("New card sort order"), selection: $newCardSortOrder) {
                Text("Card template, then gather order", bundle: .module).tag(NewCardSortOrder.template)
                Text("Gather order", bundle: .module).tag(NewCardSortOrder.noSort)
                Text("Card template, then random", bundle: .module).tag(NewCardSortOrder.templateThenRandom)
                Text("Random note, then template", bundle: .module).tag(NewCardSortOrder.randomNoteThenTemplate)
                Text("Random", bundle: .module).tag(NewCardSortOrder.randomCard)
            }
            Picker(L("New/review mix"), selection: $newMix) {
                Text("Mix with reviews", bundle: .module).tag(ReviewMix.mixWithReviews)
                Text("After reviews", bundle: .module).tag(ReviewMix.afterReviews)
                Text("Before reviews", bundle: .module).tag(ReviewMix.beforeReviews)
            }
            Picker(L("Review order"), selection: $reviewOrder) {
                Text("Mixed by day", bundle: .module).tag(ReviewCardOrder.day)
                Text("Day, then deck", bundle: .module).tag(ReviewCardOrder.dayThenDeck)
                Text("Deck, then day", bundle: .module).tag(ReviewCardOrder.deckThenDay)
                Text("Intervals — ascending", bundle: .module).tag(ReviewCardOrder.intervalsAscending)
                Text("Intervals — descending", bundle: .module).tag(ReviewCardOrder.intervalsDescending)
                Text("Ease — ascending", bundle: .module).tag(ReviewCardOrder.easeAscending)
                Text("Ease — descending", bundle: .module).tag(ReviewCardOrder.easeDescending)
                Text("Retrievability — ascending", bundle: .module).tag(ReviewCardOrder.retrievabilityAscending)
                Text("Retrievability — descending", bundle: .module).tag(ReviewCardOrder.retrievabilityDescending)
                Text("Relative overdueness", bundle: .module).tag(ReviewCardOrder.relativeOverdueness)
                Text("Random", bundle: .module).tag(ReviewCardOrder.random)
                Text("Order added", bundle: .module).tag(ReviewCardOrder.added)
                Text("Reverse order added", bundle: .module).tag(ReviewCardOrder.reverseAdded)
            }
            Picker(L("Interday learning mix"), selection: $interdayLearningMix) {
                Text("Mix with reviews", bundle: .module).tag(ReviewMix.mixWithReviews)
                Text("After reviews", bundle: .module).tag(ReviewMix.afterReviews)
                Text("Before reviews", bundle: .module).tag(ReviewMix.beforeReviews)
            }
        }
    }
}

struct BurySection: View {
    @Binding var buryNew: Bool
    @Binding var buryReviews: Bool
    @Binding var buryInterdayLearning: Bool

    var body: some View {
        Section(L("Bury siblings")) {
            Toggle(L("Bury new siblings"), isOn: $buryNew)
            Toggle(L("Bury review siblings"), isOn: $buryReviews)
            Toggle(L("Bury interday-learning siblings"), isOn: $buryInterdayLearning)
        }
    }
}

struct TimerSection: View {
    @Binding var showTimer: Bool
    @Binding var capAnswerTimeToSecs: Int
    @Binding var stopTimerOnAnswer: Bool

    var body: some View {
        Section(L("Answer timer")) {
            Toggle(L("Show answer timer"), isOn: $showTimer)
            NumberRow(label: L("Max answer seconds"), value: $capAnswerTimeToSecs, in: 1...7200)
            Toggle(L("Stop timer on answer"), isOn: $stopTimerOnAnswer)
        }
    }
}

struct AutoAdvanceSection: View {
    @Binding var secondsToShowQuestion: Double
    @Binding var secondsToShowAnswer: Double
    @Binding var questionAction: QuestionAction
    @Binding var answerAction: AnswerAction
    @Binding var waitForAudio: Bool

    var body: some View {
        Section(L("Auto-advance")) {
            LabeledSlider(
                label: L("Seconds to show question"),
                value: $secondsToShowQuestion,
                in: 0...60,
                step: 0.5,
                valueText: String(format: "%.1f s", secondsToShowQuestion)
            )
            LabeledSlider(
                label: L("Seconds to show answer"),
                value: $secondsToShowAnswer,
                in: 0...60,
                step: 0.5,
                valueText: String(format: "%.1f s", secondsToShowAnswer)
            )
            Picker(L("After question"), selection: $questionAction) {
                Text("Show answer", bundle: .module).tag(QuestionAction.showAnswer)
                Text("Show reminder", bundle: .module).tag(QuestionAction.showReminder)
            }
            Picker(L("After answer"), selection: $answerAction) {
                Text("Bury card", bundle: .module).tag(AnswerAction.buryCard)
                Text("Answer Again", bundle: .module).tag(AnswerAction.answerAgain)
                Text("Answer Hard", bundle: .module).tag(AnswerAction.answerHard)
                Text("Answer Good", bundle: .module).tag(AnswerAction.answerGood)
                Text("Show reminder", bundle: .module).tag(AnswerAction.showReminder)
            }
            Toggle(L("Wait for audio before answering"), isOn: $waitForAudio)
        }
    }
}

struct AudioSection: View {
    @Binding var disableAutoplay: Bool
    @Binding var skipQuestionWhenReplayingAnswer: Bool

    var body: some View {
        Section(L("Audio")) {
            Toggle(L("Disable autoplay audio"), isOn: $disableAutoplay)
            Toggle(L("Skip question when replaying answer"), isOn: $skipQuestionWhenReplayingAnswer)
        }
    }
}

/// Shows only what the scheduler in use reads, as the desktop does.
struct AdvancedSection: View {
    let fsrsEnabled: Bool
    @Binding var maximumReviewIntervalDays: Int
    @Binding var historicalRetentionPercent: Double
    @Binding var ignoreReviewsBefore: Date?
    @Binding var initialEasePercent: Double
    @Binding var intervalMultiplierPercent: Double
    @Binding var hardMultiplierPercent: Double
    @Binding var easyMultiplierPercent: Double
    @Binding var lapseMultiplierPercent: Double

    var body: some View {
        Section {
            NumberRow(label: L("Maximum review interval (days)"), value: $maximumReviewIntervalDays, in: 1...36500)
            if fsrsEnabled {
                fsrsRows
            } else {
                intervalRows
            }
        } header: {
            Text("Advanced", bundle: .module)
        } footer: {
            if maximumReviewIntervalDays < 180 {
                Text("A maximum interval of less than 6 months is not recommended.", bundle: .module)
            }
        }
    }

    @ViewBuilder
    private var fsrsRows: some View {
        PercentSlider(label: L("Historical retention"), percent: $historicalRetentionPercent, in: 50...100)
        Toggle(L("Ignore reviews before a date"), isOn: Binding(
            get: { ignoreReviewsBefore != nil },
            set: { ignoreReviewsBefore = $0 ? .now : nil }
        ))
        if let date = Binding($ignoreReviewsBefore) {
            DatePicker(L("Date"), selection: date, in: ...Date.now, displayedComponents: .date)
        }
    }

    @ViewBuilder
    private var intervalRows: some View {
        PercentSlider(label: L("Starting ease"), percent: $initialEasePercent, in: 131...500)
        PercentSlider(label: L("Easy multiplier"), percent: $easyMultiplierPercent, in: 100...500)
        PercentSlider(label: L("Interval multiplier"), percent: $intervalMultiplierPercent, in: 50...200)
        PercentSlider(label: L("Hard multiplier"), percent: $hardMultiplierPercent, in: 50...130)
        PercentSlider(label: L("New interval after a lapse"), percent: $lapseMultiplierPercent, in: 0...100)
    }
}

struct FsrsSection: View {
    @Binding var fsrsEnabled: Bool
    @Binding var retentionScope: ScopedValue<Float>.Scope
    @Binding var desiredRetentionPercent: Double
    @Binding var rescheduleCards: Bool
    @Binding var fsrsHealthCheck: Bool
    @Binding var fsrsWeightsText: String
    let isOptimizingFsrs: Bool
    let onOptimizeCurrent: () -> Void
    let onCancelOptimize: () -> Void
    let onOpenSimulatorReview: () -> Void
    let onOpenSimulatorWorkload: () -> Void
    let onOptimizeAll: () -> Void

    var body: some View {
        Section {
            Toggle(L("Enable FSRS"), isOn: $fsrsEnabled)

            if fsrsEnabled {
                VStack(spacing: AmgiSpacing.sm) {
                    PercentSlider(label: L("Desired retention"), percent: $desiredRetentionPercent, in: 70...99)
                    Picker(L("Desired retention"), selection: $retentionScope) {
                        Text("Preset", bundle: .module).tag(ScopedValue<Float>.Scope.preset)
                        Text("This deck", bundle: .module).tag(ScopedValue<Float>.Scope.deck)
                    }
                    .pickerStyle(.segmented)
                }
                Toggle(L("Reschedule cards on change"), isOn: $rescheduleCards)
                Toggle(L("Check health when optimizing"), isOn: $fsrsHealthCheck)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Weights", bundle: .module).amgiFont(.body)
                    TextField(
                        L("Space- or comma-separated parameters"),
                        text: $fsrsWeightsText,
                        axis: .vertical
                    )
                    .lineLimit(2...6)
                    .amgiFont(.caption, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                }

                Button(action: onOptimizeCurrent) {
                    HStack {
                        if isOptimizingFsrs { ProgressView().controlSize(.small) }
                        Text(isOptimizingFsrs ? "Optimizing…" : "Optimize Weights", bundle: .module)
                    }
                }
                .disabled(isOptimizingFsrs)

                if isOptimizingFsrs {
                    Button(L("Cancel"), role: .cancel, action: onCancelOptimize)
                }

                Button(action: onOpenSimulatorReview) {
                    Label(L("Open FSRS Simulator"), systemImage: "chart.line.uptrend.xyaxis")
                }
                .disabled(isOptimizingFsrs)

                Button(action: onOpenSimulatorWorkload) {
                    Label(L("Help Me Decide (Workload)"), systemImage: "scale.3d")
                }
                .disabled(isOptimizingFsrs)

                Button(action: onOptimizeAll) {
                    HStack {
                        if isOptimizingFsrs { ProgressView().controlSize(.small) }
                        Text("Optimize All Presets", bundle: .module)
                    }
                }
                .disabled(isOptimizingFsrs)
            }
        } header: {
            Text("FSRS", bundle: .module)
        } footer: {
            if fsrsEnabled, rescheduleCards {
                Text("Many cards may become due when you save, and each moved card gets an entry in its review history. Use this rarely.", bundle: .module)
            }
        }
    }
}

struct EasyDaysSection: View {
    let fsrsEnabled: Bool
    @Binding var easyDayPercentages: [Double]

    @Environment(\.palette) private var palette

    var body: some View {
        // Only shown when FSRS is enabled, matching Anki desktop's gating.
        // The same three levels too: the engine treats exactly 100% as normal,
        // exactly 0% as minimum and everything else as reduced.
        Section {
            if fsrsEnabled {
                ForEach(0..<7, id: \.self) { idx in
                    Picker(Self.weekdayLabel(idx), selection: $easyDayPercentages[idx]) {
                        Text("Normal", bundle: .module).tag(100.0)
                        Text("Reduced", bundle: .module).tag(50.0)
                        Text("Minimum", bundle: .module).tag(0.0)
                    }
                }
            } else {
                Text("Enable FSRS to configure Easy Days.", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
            }
        } header: {
            Text("Easy Days", bundle: .module)
        } footer: {
            Text("Get fewer reviews on the weekdays you choose. Reviews move to the days around them.", bundle: .module)
        }
    }
}

struct ApplySection: View {
    @Binding var applyToChildren: Bool

    var body: some View {
        Section {
            Toggle(L("Apply to subdecks"), isOn: $applyToChildren)
        } footer: {
            Text("Settings will be applied to this deck and any nested subdecks that share its preset.", bundle: .module)
        }
    }
}

/// Reused across sections: "<label> ...... <valueText>" with a slider below.
struct LabeledSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let valueText: String

    @Environment(\.palette) private var palette

    init(label: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, valueText: String) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.valueText = valueText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(valueText).foregroundStyle(palette.textSecondary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

struct PercentSlider: View {
    let label: String
    @Binding var percent: Double
    let range: ClosedRange<Double>

    init(label: String, percent: Binding<Double>, in range: ClosedRange<Double>) {
        self.label = label
        _percent = percent
        self.range = range
    }

    var body: some View {
        LabeledSlider(
            label: label,
            value: $percent,
            in: range,
            step: 1,
            valueText: (percent / 100).formatted(.percent.precision(.fractionLength(0...2)))
        )
    }
}

/// "<label> ...... <number>", typed. The value follows each keystroke, so Save
/// never misses the last one, and stays within `range` throughout.
struct NumberRow: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    @State private var draft: String?
    @FocusState private var isFocused: Bool

    init(label: String, value: Binding<Int>, in range: ClosedRange<Int>) {
        self.label = label
        _value = value
        self.range = range
    }

    var body: some View {
        // `LabeledContent` puts a field under any label it cannot share the
        // width with evenly.
        HStack {
            Text(label)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField(text: Binding(
                get: { draft ?? String(value) },
                set: { text in
                    // Any script's digits: an Arabic keyboard types ٢٠.
                    let digits = text.compactMap(\.wholeNumberValue).prefix(9)
                    draft = digits.map(String.init).joined()
                    guard !digits.isEmpty else { return }
                    value = min(max(digits.reduce(0) { $0 * 10 + $1 }, range.lowerBound), range.upperBound)
                }
            ), prompt: Text(verbatim: String(value))) {
                Text(label)
            }
            .focused($isFocused)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(minWidth: 72)
            .fixedSize()
        }
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onChange(of: isFocused) { _, focused in
            // Typing replaces the number; leaving without typing keeps it.
            draft = focused ? "" : nil
        }
    }
}

private extension EasyDaysSection {
    /// Anki stores easyDaysPercentages indexed Mon=0..Sun=6. Use fixed
    /// short labels rather than `Calendar.shortWeekdaySymbols` so the UI
    /// order matches the underlying storage regardless of locale.
    static func weekdayLabel(_ idx: Int) -> String {
        [L("Monday"), L("Tuesday"), L("Wednesday"), L("Thursday"), L("Friday"), L("Saturday"), L("Sunday")][idx]
    }
}
