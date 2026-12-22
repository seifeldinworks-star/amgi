//
//  AddQuestionsSheet.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// "I solved these UWorld questions": paste the numbers, say how it went.
struct AddQuestionsSheet: View {
    @State private var model = AddQuestionsModel()
    let onSaved: () async -> Void

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("Question bank"), selection: $model.bank) {
                        ForEach([QuestionBank.uworld, .amboss]) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField(L("17247, 5604, 102204"), text: $model.text, axis: .vertical)
                        .lineLimit(3...8)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Question numbers", bundle: .module)
                } footer: {
                    if let saved = model.savedCount {
                        Label(L("Saved \(saved) questions"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(palette.positive)
                    } else {
                        Text("Paste them from the question bank. Commas, spaces or new lines are all fine.", bundle: .module)
                    }
                }
                if !model.found.ids.isEmpty { results }
            }
            .amgiScreenBackground()
            .safeAreaInset(edge: .bottom) { saveButtons }
            .navigationTitle(L("Add Questions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
            .task(id: [model.bank.rawValue, model.text]) {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                await model.lookUp()
            }
            .sensoryFeedback(trigger: model.savedCount) { _, saved in saved == nil ? nil : .success }
            .alert(L("Something Went Wrong"), isPresented: Binding(
                get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let found = model.found
        Section(L("\(found.ids.count) questions")) {
            ForEach(found.counts, id: \.system) { system, count in
                LabeledContent { Text("\(count)").monospacedDigit() } label: {
                    Label(system.title, systemImage: system.symbol)
                }
            }
            if !found.unknown.isEmpty {
                Picker(L("System of the other \(found.unknown.count)"), selection: $model.systemOfUnknown) {
                    Text("Not Sorted", bundle: .module).tag(MedicalSystem?.none)
                    ForEach(MedicalSystem.allCases) { Text($0.title).tag(Optional($0)) }
                }
            }
        }
        if !found.suspended.isEmpty {
            Section {
                Toggle(L("Unsuspend \(found.suspended.count) cards"), isOn: $model.unsuspendsCards)
            } footer: {
                Text("The cards made from these questions join your study queue.", bundle: .module)
            }
        }
    }

    private var saveButtons: some View {
        HStack(spacing: AmgiSpacing.md) {
            saveButton(L("Got Wrong"), symbol: "xmark", color: palette.fill(.danger), correct: false)
            saveButton(L("Got Right"), symbol: "checkmark", color: palette.fill(.positive), correct: true)
        }
        .padding()
        .background(palette.background)
    }

    private func saveButton(_ title: String, symbol: String, color: Color, correct: Bool) -> some View {
        Button {
            Task {
                await model.save(correct: correct)
                await onSaved()
            }
        } label: {
            Label(title, systemImage: symbol)
                .amgiFont(.bodyEmphasis)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AmgiSpacing.md)
        }
        .buttonStyle(AmgiFilledButtonStyle(color))
        .disabled(!model.canSave)
    }
}
