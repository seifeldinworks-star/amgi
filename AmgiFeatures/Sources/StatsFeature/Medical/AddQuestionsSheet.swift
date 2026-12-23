//
//  AddQuestionsSheet.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import BrowseFeature
import Dependencies
import ReviewFeature
package import SwiftUI
import Theme
import UI

/// "I solved these UWorld questions": paste the numbers, tick their cards, add
/// them to the reviews, say how it went.
package struct AddQuestionsSheet: View {
    @State private var model = AddQuestionsModel()
    @State private var isAsking = false
    @State private var isAskingHowSure = false
    @State private var isPickingDeck = false
    @State private var studied: DeckID?
    @FocusState private var isTyping: Bool
    private let onSaved: () async -> Void

    @Dependency(\.collectionStore) private var store
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    package init(onSaved: @escaping () async -> Void) {
        self.onSaved = onSaved
    }

    package var body: some View {
        NavigationStack {
            AmgiForm {
                Section {
                    Picker(L("Question bank"), selection: $model.bank) {
                        ForEach([QuestionBank.uworld, .amboss]) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: AmgiSpacing.md) {
                        TextField(L("17247, 5604, 102204"), text: $model.text, axis: .vertical)
                            .lineLimit(1...8)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($isTyping)
                        // Without the keyboard, which would cover the cards.
                        PasteButton(payloadType: String.self) { texts in
                            model.text = texts.joined(separator: "\n")
                            isTyping = false
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                    }
                } header: {
                    Text("Question numbers", bundle: .module)
                } footer: {
                    if let saved = model.savedCount {
                        Label(L("Saved \(saved) questions"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(palette.positive)
                    } else if !model.cards.notes.isEmpty {
                        // The cards need the room.
                        EmptyView()
                    } else if model.bank == .amboss {
                        Text("In AMBOSS, tap Get Anki Cards and then Copy Anki query, and paste it here. Question numbers are fine too.", bundle: .module)
                    } else {
                        Text("Paste them from the question bank. Commas, spaces or new lines are all fine.", bundle: .module)
                    }
                }
                if !model.found.ids.isEmpty { results }
                if !model.cards.notes.isEmpty {
                    deck
                    list
                    actions
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .safeAreaInset(edge: .bottom) { bottomBar }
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
            .task { await model.loadDecks() }
            .sensoryFeedback(trigger: model.addedCount) { _, added in added == nil ? nil : .success }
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
        Section {
            // Closed, so that the cards are the first thing below the numbers.
            DisclosureGroup(L("\(found.ids.count) questions")) {
                ForEach(found.counts, id: \.system) { system, count in
                    LabeledContent { Text("\(count)").monospacedDigit() } label: {
                        Label(system.title, systemImage: system.symbol)
                    }
                }
            }
            if !found.unknown.isEmpty {
                Picker(L("System of the other \(found.unknown.count)"), selection: $model.systemOfUnknown) {
                    Text("Not Sorted", bundle: .module).tag(MedicalSystem?.none)
                    ForEach(MedicalSystem.allCases) { Text($0.title).tag(Optional($0)) }
                }
            }
        } footer: {
            if model.cards.questionsWithoutCards > 0 {
                Text("\(model.cards.questionsWithoutCards) questions have no cards in your collection", bundle: .module)
            }
        }
    }

    private var deck: some View {
        Section {
            Button { isPickingDeck = true } label: {
                LabeledContent(L("Deck")) {
                    Text(model.deckName.map(DeckName.last) ?? L("Keep in Current Deck"))
                        .foregroundStyle(palette.accent)
                }
                .foregroundStyle(palette.textPrimary)
            }
            .sheet(isPresented: $isPickingDeck) {
                FilterPicker(
                    title: L("Deck"), allTitle: L("Keep in Current Deck"),
                    names: model.decks.map(\.name), isFlat: true, selection: $model.deckName
                )
            }
        } header: {
            Text("Cards of These Questions", bundle: .module)
        } footer: {
            if model.deckID == nil {
                Text("Adding unsuspends the ticked cards. They stay in the decks they are in.", bundle: .module)
            } else {
                Text("Adding unsuspends the ticked cards and moves them to this deck. If you delete this deck later, its cards are deleted too.", bundle: .module)
            }
        }
        .disabled(model.isChangingCards)
    }

    private var actions: some View {
        let (chosen, suspended) = (model.cards.ids.count, model.cards.suspended.count)
        return Section {
            Button(L("Study \(chosen) Cards"), systemImage: "play.fill") { isAsking = true }
                .disabled(chosen == 0)
                .confirmationDialog(L("Study \(chosen) Cards"), isPresented: $isAsking, titleVisibility: .visible) {
                    Button(L("Study")) { Task { studied = await model.study() } }
                } message: {
                    if suspended > 0 {
                        Text("\(suspended) of them are suspended: they come back to your reviews for good.", bundle: .module)
                    } else {
                        Text("Answers count as normal reviews.", bundle: .module)
                    }
                }
            NavigationLink {
                BrowseView(title: L("Cards of These Questions"), scope: model.cards.search)
            } label: {
                Label(L("Show Notes"), systemImage: "magnifyingglass")
            }
        }
        .disabled(model.isChangingCards)
    }

    private var list: some View {
        Section {
            ForEach(model.cards.notes, content: row)
        } header: {
            HStack {
                Text("\(model.cards.chosen.count) of \(model.cards.notes.count) ticked", bundle: .module)
                Spacer()
                Button(model.allAreTicked ? L("Deselect All") : L("Select All")) { model.toggleAll() }
                    .amgiFont(.caption)
            }
        }
        .disabled(model.isChangingCards)
    }

    private func row(_ note: AddQuestionsModel.Cards.Note) -> some View {
        let isTicked = !model.cards.unticked.contains(note.id)
        let title = note.record.fields.lazy.map(CardText.title).first { !$0.isEmpty }
        return Button { model.toggle(note.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isTicked ? palette.accent : palette.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                    Text(title ?? L("No text"))
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(4)
                    HStack(spacing: AmgiSpacing.sm) {
                        if note.cards.count > 1 { Text("\(note.cards.count) cards", bundle: .module) }
                        if note.suspended.isEmpty { Text("Already in your reviews", bundle: .module) }
                    }
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isTicked ? .isSelected : [])
    }

    private var bottomBar: some View {
        VStack(spacing: AmgiSpacing.md) {
            // While typing, the keyboard leaves no room for it.
            if !model.cards.notes.isEmpty, !isTyping { addButton }
            HStack(spacing: AmgiSpacing.md) {
                saveButton(L("Got Wrong"), symbol: "xmark", color: palette.fill(.danger)) { isAskingHowSure = true }
                    .confirmationDialog(
                        L("Were you sure of your answers?"), isPresented: $isAskingHowSure, titleVisibility: .visible
                    ) {
                        Button(L("I Was Sure")) { save(correct: false, wasSure: true) }
                        Button(L("I Was Not Sure")) { save(correct: false, wasSure: false) }
                    } message: {
                        Text("If you were sure, the cards of these questions come before those of your other mistakes.", bundle: .module)
                    }
                saveButton(L("Got Right"), symbol: "checkmark", color: palette.fill(.positive)) { save(correct: true) }
            }
        }
        .padding()
        .background(palette.background)
    }

    private var addButton: some View {
        Button {
            Task { await model.add() }
        } label: {
            Label(
                model.addedCount.map { L("Added \($0) cards") } ?? L("Add \(model.toAdd.count) Cards"),
                systemImage: model.addedCount == nil ? "plus" : "checkmark"
            )
            .amgiFont(.bodyEmphasis)
            .frame(maxWidth: .infinity)
            .padding(.vertical, AmgiSpacing.md)
        }
        .buttonStyle(AmgiFilledButtonStyle(palette.fill(.info)))
        .disabled(model.toAdd.isEmpty || model.isChangingCards)
    }

    private func save(correct: Bool, wasSure: Bool? = nil) {
        Task {
            await model.save(correct: correct, wasSure: wasSure)
            await onSaved()
        }
    }

    private func saveButton(
        _ title: String, symbol: String, color: Color, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .amgiFont(.bodyEmphasis)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AmgiSpacing.md)
        }
        .buttonStyle(AmgiFilledButtonStyle(color))
        .disabled(!model.canSave)
    }
}
