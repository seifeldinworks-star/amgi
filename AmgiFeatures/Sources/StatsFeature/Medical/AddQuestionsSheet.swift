//
//  AddQuestionsSheet.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import BrowseFeature
import Dependencies
import ReviewFeature
import SwiftUI
import Theme
import UI

/// "I solved these UWorld questions": paste the numbers, say how it went, study
/// the cards.
struct AddQuestionsSheet: View {
    @State private var model = AddQuestionsModel()
    @State private var isAsking = false
    @State private var studied: DeckID?
    let onSaved: () async -> Void

    @Dependency(\.collectionStore) private var store
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AmgiForm {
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
                    } else if model.bank == .amboss {
                        Text("In AMBOSS, tap Get Anki Cards and then Copy Anki query, and paste it here. Question numbers are fine too.", bundle: .module)
                    } else {
                        Text("Paste them from the question bank. Commas, spaces or new lines are all fine.", bundle: .module)
                    }
                }
                if !model.found.ids.isEmpty { results }
                if !model.cards.all.isEmpty { cards }
            }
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
            .fullScreenCover(item: $studied) { deck in
                ReviewView(deckId: deck) {
                    studied = nil
                    store.invalidateAll()
                }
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
    }

    private var cards: some View {
        let (all, suspended) = (model.cards.all.count, model.cards.suspended.count)
        return Section {
            if suspended > 0 {
                if model.found.ids.isEmpty {
                    Button(L("Unsuspend \(suspended) cards"), systemImage: "play.circle") {
                        Task { await model.unsuspend() }
                    }
                } else {
                    Toggle(L("Unsuspend \(suspended) cards"), isOn: $model.unsuspendsCards)
                }
            }
            NavigationLink {
                BrowseView(title: L("Cards of These Questions"), scope: model.cards.search)
            } label: {
                Label(L("Show Notes"), systemImage: "magnifyingglass")
            }
            Button(L("Study \(all) Cards"), systemImage: "play.fill") { isAsking = true }
                .confirmationDialog(L("Study \(all) Cards"), isPresented: $isAsking, titleVisibility: .visible) {
                    Button(L("Study")) { Task { studied = await model.study() } }
                } message: {
                    if suspended > 0 {
                        Text("\(suspended) of them are suspended: they come back to your reviews for good.", bundle: .module)
                    } else {
                        Text("Answers count as normal reviews.", bundle: .module)
                    }
                }
        } header: {
            Text("Cards of These Questions", bundle: .module)
        } footer: {
            if suspended > 0 {
                Text("The cards made from these questions join your study queue.", bundle: .module)
            }
        }
        .disabled(model.isChangingCards)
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
