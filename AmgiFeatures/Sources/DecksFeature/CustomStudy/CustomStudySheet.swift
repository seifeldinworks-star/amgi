//
//  CustomStudySheet.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import ReviewFeature
import SwiftUI
import Theme
import UI

/// Studying outside the daily plan, as in Anki's Custom Study.
struct CustomStudySheet: View {
    @State private var model: CustomStudyModel
    @State private var studied: DeckID?
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    init(deck: DeckInfo?) { _model = State(initialValue: CustomStudyModel(deck: deck)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                    Text(model.deck.map { DeckName.last($0.name) } ?? L("Whole Collection"))
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                    AmgiCard(cornerRadius: AmgiRadius.inset, contentInsets: EdgeInsets()) {
                        VStack(spacing: 0) {
                            ForEach(CustomStudyModel.Mode.allCases, id: \.self) { mode in
                                row(mode)
                                if mode != CustomStudyModel.Mode.allCases.last { Divider() }
                            }
                        }
                    }
                    Text(model.study(model.mode)?.reschedules ?? true
                        ? L("Your answers count as normal reviews.")
                        : L("This is only practice: your schedule stays as it is."))
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(AmgiSpacing.lg)
            }
            .background(palette.background)
            .safeAreaInset(edge: .bottom) { footer }
            .navigationTitle(L("Custom Study"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
            .navigationDestination(for: TagChoice.self) { _ in TagChoiceView(tags: model.tags, tag: $model.tag) }
        }
        .task { await model.loadTags() }
        .task(id: model.asked) { await model.count() }
        .messageAlert(L("Couldn't Start"), message: $model.errorMessage)
        .fullScreenCover(item: $studied) { deck in
            ReviewView(deckId: deck) {
                studied = nil
                store.invalidateAll()
                dismiss()
            }
        }
    }

    // MARK: - Choices

    private func row(_ mode: CustomStudyModel.Mode) -> some View {
        let isChosen = model.mode == mode
        return VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            Button {
                withAnimation(AmgiMotion.quick) { model.mode = mode }
            } label: {
                HStack(spacing: AmgiSpacing.md) {
                    AmgiIconView(mode.icon, size: 36)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(mode.title).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                        Text(mode.detail).amgiFont(.caption).foregroundStyle(palette.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let count = model.count(of: mode) {
                        Text(count, format: .number)
                            .amgiFont(.bodyEmphasis, .monospacedDigits)
                            .foregroundStyle(count > 0 ? palette.textPrimary : palette.textTertiary)
                            .accessibilityLabel(L("\(count) cards"))
                    }
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isChosen ? palette.accent : palette.textTertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            if isChosen { options(mode) }
        }
        .padding(AmgiSpacing.md)
    }

    @ViewBuilder
    private func options(_ mode: CustomStudyModel.Mode) -> some View {
        Group {
            switch mode {
            case .forgotten: daysStepper(L("In the last \(model.forgottenDays) days"), $model.forgottenDays)
            case .ahead: daysStepper(L("In the next \(model.aheadDays) days"), $model.aheadDays)
            case .preview: daysStepper(L("In the last \(model.previewDays) days"), $model.previewDays)
            case .leeches:
                if let leeches = model.suspendedLeeches, leeches > 0 {
                    Toggle(L("Bring back \(leeches) suspended leeches"), isOn: $model.bringsBackLeeches)
                }
            case .tag:
                NavigationLink(value: TagChoice()) {
                    HStack {
                        Text(model.tag.map(TagChoiceView.name) ?? L("Choose a Tag"))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                Picker(L("Cards"), selection: $model.tagState) {
                    Text("Due", bundle: .module).tag(CustomStudy.CardState.due)
                    Text("New", bundle: .module).tag(CustomStudy.CardState.new)
                    Text("All", bundle: .module).tag(CustomStudy.CardState.all)
                }
                .pickerStyle(.segmented)
            case .cram: EmptyView()
            }
        }
        .amgiFont(.body)
    }

    private func daysStepper(_ title: String, _ days: Binding<Int>) -> some View {
        Stepper(title, value: days, in: CustomStudyModel.days)
    }

    // MARK: - Start

    private var footer: some View {
        VStack(spacing: AmgiSpacing.md) {
            HStack {
                Text("At most", bundle: .module)
                Spacer()
                Picker(L("At most"), selection: $model.limit) {
                    ForEach(CustomStudyModel.limits, id: \.self) { Text("\($0) cards", bundle: .module).tag($0) }
                }
                .tint(palette.accent)
            }
            .amgiFont(.body)
            StudyButton(
                title: model.sessionSize > 0 ? L("Study \(model.sessionSize) Cards") : L("No cards to study"),
                isDisabled: model.sessionSize == 0 || model.isStarting
            ) {
                Task { studied = await model.start() }
            }
        }
        .padding(AmgiSpacing.lg)
        .background(palette.surface)
    }
}

private struct TagChoice: Hashable {}

private extension CustomStudyModel.Mode {
    var icon: AmgiIcon {
        switch self {
        case .forgotten: .forgotten
        case .ahead: .ahead
        case .preview: .preview
        case .leeches: .leech
        case .tag: .tag
        case .cram: .bolt
        }
    }

    var title: String {
        switch self {
        case .forgotten: L("Forgotten Cards")
        case .ahead: L("Study Ahead")
        case .preview: L("Preview New Cards")
        case .leeches: L("Leeches")
        case .tag: L("One Tag")
        case .cram: L("Cram")
        }
    }

    var detail: String {
        switch self {
        case .forgotten: L("What you answered Again")
        case .ahead: L("Cards due in the next days")
        case .preview: L("Look at what you added")
        case .leeches: L("What you forget again and again")
        case .tag: L("One topic from any deck")
        case .cram: L("Everything you started, weakest first")
        }
    }
}

/// Every tag of the collection, to choose one.
private struct TagChoiceView: View {
    let tags: [String]
    @Binding var tag: String?

    @State private var text = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    /// A big collection has tens of thousands of tags.
    private static let shown = 300

    static func name(_ tag: String) -> String {
        tag.replacingOccurrences(of: "::", with: " › ").replacingOccurrences(of: "_", with: " ")
    }

    var body: some View {
        let words = text.split(separator: " ")
        let found = tags.lazy.filter { tag in
            words.allSatisfy { Self.name(tag).localizedCaseInsensitiveContains($0) }
        }
        List {
            ForEach(Array(found.prefix(Self.shown)), id: \.self) { item in
                Button {
                    tag = item
                    dismiss()
                } label: {
                    HStack {
                        Text(Self.name(item)).foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 0)
                        if item == tag { Image(systemName: "checkmark").foregroundStyle(palette.accent) }
                    }
                }
                .accessibilityAddTraits(item == tag ? .isSelected : [])
            }
            .listRowBackground(palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle(L("Choose a Tag"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
#Preview {
    withDependencies {
        $0.cardClient = .previewValue
        $0.deckClient = .previewValue
        $0.tagClient = .previewValue
    } operation: {
        CustomStudySheet(deck: .sample)
    }
}
#endif
