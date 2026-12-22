//
//  QuestionListSheet.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
package import SwiftUI
import Theme
import UI
import UIKit

/// From cards to questions: copies the numbers of the questions the cards were
/// made from, to build a test in the question bank.
package struct QuestionListSheet: View {
    @State private var model: QuestionListModel
    @State private var isForgetting = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    /// - Parameters:
    ///   - search: finds the notes the cards belong to.
    ///   - onlyStarted: starts with only the cards the user has studied.
    package init(search: String, onlyStarted: Bool = false) {
        _model = State(initialValue: QuestionListModel(search: search, onlyStarted: onlyStarted))
    }

    package var body: some View {
        NavigationStack {
            content
                .navigationTitle(L("Question Numbers"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done")) { dismiss() }
                    }
                }
                .messageAlert(L("Something Went Wrong"), message: $model.errorMessage)
        }
        .task { await model.load() }
        .task(id: model.onlyStarted) { await model.count() }
        .sensoryFeedback(trigger: model.copied) { _, copied in copied.isEmpty ? nil : .success }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background)
        case .failed(let message):
            ContentUnavailableView {
                Label(L("Search Failed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(L("Try Again")) { Task { await model.load() } }
            }
        case .loaded where model.banks.isEmpty && !model.onlyStarted:
            ContentUnavailableView(
                L("No Question Numbers"),
                systemImage: "list.number",
                description: Text("The tags of these cards name no UWorld or AMBOSS question. The cards of the AnKing deck have such tags.", bundle: .module)
            )
        case .loaded:
            form
        }
    }

    private var form: some View {
        AmgiForm {
            group
            portion
            if model.shownBank == .amboss, !model.systems.isEmpty { systems }
            options
        }
    }

    // MARK: - Sections

    private var group: some View {
        Section {
            if model.banks.count > 1 {
                Picker(L("Question bank"), selection: Binding(get: { model.shownBank }, set: { model.bank = $0 })) {
                    ForEach(model.banks) { Text(verbatim: $0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            } else if let bank = model.banks.first {
                LabeledContent(L("Question bank"), value: bank.rawValue)
            }
            if model.exams.count > 1 {
                Picker(L("Exam"), selection: Binding(get: { model.shownExam }, set: { model.exam = $0 })) {
                    ForEach(model.exams, id: \.self) { exam in
                        Text(verbatim: exam?.rawValue ?? L("Other")).tag(exam)
                    }
                }
                .pickerStyle(.segmented)
            }
            LabeledContent(L("Questions")) { Text(model.questions.count, format: .number) }
            LabeledContent(L("Already done")) { Text(model.questions.count - model.remaining.count, format: .number) }
        }
    }

    private var portion: some View {
        Section {
            if model.next.isEmpty {
                Text("No questions left.", bundle: .module).foregroundStyle(palette.textSecondary)
            } else {
                Text(verbatim: model.next.joined(separator: ", "))
                    .amgiFont(.body, .monospacedDigits)
                    .lineLimit(6)
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = model.copy()
                } label: {
                    Label(
                        model.isCopied ? L("Copied") : L("Copy \(model.next.count) Questions"),
                        systemImage: model.isCopied ? "checkmark" : "doc.on.doc"
                    )
                }
                if model.isCopied, model.hidesDone {
                    Button(L("Mark as Done"), systemImage: "checkmark.circle") {
                        Task { await model.markDone() }
                    }
                }
            }
        } header: {
            Text("Next Questions", bundle: .module)
        } footer: {
            if model.shownBank == .amboss {
                Text("AMBOSS does not say how to start a session from numbers. Choose the systems below there instead.", bundle: .module)
            } else {
                Text("In UWorld, create a test, choose Custom and paste the numbers. A number that UWorld refuses is a question it has retired.", bundle: .module)
            }
        }
    }

    private var systems: some View {
        Section {
            ForEach(model.systems, id: \.system) { system, count in
                LabeledContent { Text(count, format: .number) } label: {
                    Label(system.title, systemImage: system.symbol)
                }
            }
        } header: {
            Text("Systems of These Questions", bundle: .module)
        }
    }

    private var options: some View {
        Section {
            Picker(L("Questions at a time"), selection: $model.portion) {
                ForEach(QuestionListModel.portions, id: \.self) { portion in
                    if portion == .max {
                        Text("All", bundle: .module).tag(portion)
                    } else {
                        Text(portion, format: .number).tag(portion)
                    }
                }
            }
            Toggle(L("Only cards you have studied"), isOn: $model.onlyStarted)
            Toggle(L("Hide questions you did"), isOn: $model.hidesDone)
            if model.markedCount > 0 {
                Button(L("Forget Questions Marked as Done"), role: .destructive) { isForgetting = true }
                    .confirmationDialog(
                        L("Forget \(model.markedCount) questions marked as done?"),
                        isPresented: $isForgetting, titleVisibility: .visible
                    ) {
                        Button(L("Forget"), role: .destructive) { Task { await model.forgetDone() } }
                        Button(L("Cancel"), role: .cancel) {}
                    } message: {
                        Text("Questions with a result in Statistics stay done.", bundle: .module)
                    }
            }
        } footer: {
            Text("The questions behind most of these cards come first. Write down how they went in Statistics, under Medical Systems.", bundle: .module)
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.noteClient.search = { _, _ in [NoteID(1), NoteID(2)] }
        $0.questionLogClient.load = { QuestionLog() }
        $0.questionLogClient.save = { _ in }
        $0.statsClient.studyData = {
            StudyData(
                tags: [
                    "#AK_Step1_v12::#UWorld::Step::17247", "#AK_Step2_v12::#UWorld::Step::5604",
                    "#AK_Step1_v12::#AMBOSS::0jae_4", "#AK_Step1_v12::^Systems::Renal",
                ],
                notes: [.init(id: NoteID(1), tags: [0, 1, 3]), .init(id: NoteID(2), tags: [0, 2, 3])]
            )
        }
    }
    return QuestionListSheet(search: "")
}
#endif
