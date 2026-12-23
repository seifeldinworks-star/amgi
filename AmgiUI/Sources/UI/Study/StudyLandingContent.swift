//
//  StudyLandingContent.swift
//  UI
//
//  Created by Vladimir Gusev on 15.05.2026.
//

public import SwiftUI
import Theme

/// Pure rendering surface for the Study landing screen. Owns no I/O.
/// The container in the app target loads data and maps it to the
/// single `State` value passed here.
public struct StudyLandingContent: View {
    public enum State: Equatable, Sendable {
        case loading
        case empty
        case failed(String)
        case loaded(
            summary: StudySummaryData,
            decks: [StudyDeckRowData]
        )
    }

    let state: State
    /// Above the due cards. It comes from another module.
    let session: AnyView?
    let onBeginSession: () -> Void
    let onSelectDeck: (Int64) -> Void
    let onRefresh: () async -> Void

    @Environment(\.palette) private var palette

    public init(
        state: State,
        session: AnyView? = nil,
        onBeginSession: @escaping () -> Void,
        onSelectDeck: @escaping (Int64) -> Void,
        onRefresh: @escaping () async -> Void
    ) {
        self.state = state
        self.session = session
        self.onBeginSession = onBeginSession
        self.onSelectDeck = onSelectDeck
        self.onRefresh = onRefresh
    }

    public var body: some View {
        switch state {
        case .loading:
            loadingView
        case .empty:
            emptyView
        case .failed(let message):
            ContentUnavailableView {
                Label(L("Couldn't Load Decks"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(L("Try Again")) { Task { await onRefresh() } }
                    .buttonStyle(AmgiPrimaryButtonStyle())
            }
        case let .loaded(summary, decks):
            loadedScrollView(summary: summary, decks: decks)
        }
    }

    // MARK: - Loading

    private var loadingView: some View {
        ProgressView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Empty

    private var emptyView: some View {
        ContentUnavailableView(
            L("No decks yet"),
            systemImage: "graduationcap",
            description: Text("Add an Anki deck to get started.", bundle: .module)
        )
    }

    // MARK: - Loaded scroll view (whole page scrolls, no pinned hero)

    private func loadedScrollView(
        summary: StudySummaryData,
        decks: [StudyDeckRowData]
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                inlineHeader(summary: summary)
                session
                AmgiCard(background: palette.banner.map(AmgiCardBackground.filled) ?? .surface) {
                    StudyDueContent(summary: summary, pagePalette: palette, onBegin: onBeginSession)
                }
                upNextSection(decks: decks)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .amgiScreenBackground()
        .refreshable { await onRefresh() }
    }

    // MARK: - Inline header

    private func inlineHeader(summary: StudySummaryData) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(summary.todayLabel)
                .amgiFont(.displayHero)
                .foregroundStyle(palette.textPrimary)
            Text(summary.subtitleLabel)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(.top, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Up Next

    @ViewBuilder
    private func upNextSection(decks: [StudyDeckRowData]) -> some View {
        if !decks.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader(L("Up Next"))
                    .padding(.bottom, 4)
                AmgiCard(
                    background: .surface,
                    cornerRadius: AmgiRadius.inset,
                    contentInsets: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
                ) {
                    VStack(spacing: 0) {
                        ForEach(decks) { deck in
                            StudyDeckRow(data: deck) { onSelectDeck(deck.id) }
                                .padding(.horizontal, 12)
                            if deck.id != decks.last?.id {
                                Divider()
                                    .padding(.leading, 12)
                            }
                        }
                    }
                }
            }
            .padding(.top, 20)
        }
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .amgiFont(.sectionHeading)
            .foregroundStyle(palette.textPrimary)
            .padding(.bottom, 8)
    }
}

private struct StudyDueContent: View {
    let summary: StudySummaryData
    /// The palette outside the card, for the pill that sits on it.
    let pagePalette: Palette
    let onBegin: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            if summary.totalDue > 0 {
                VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                    Text(summary.totalDue, format: .number)
                        .amgiFont(size: 64, weight: .bold, tracking: -1.2, relativeTo: .largeTitle)
                        .foregroundStyle(palette.textPrimary)
                        .contentTransition(.numericText())
                        .animation(AmgiMotion.standard, value: summary.totalDue)
                    HStack(spacing: AmgiSpacing.sm) {
                        Text("Due now", bundle: .module)
                            .amgiFont(.body)
                            .foregroundStyle(palette.textSecondary)
                        DeckCountBadges(
                            newCount: summary.newCount,
                            learnCount: summary.learnCount,
                            reviewCount: summary.reviewCount
                        )
                        .padding(.horizontal, AmgiSpacing.md)
                        .padding(.vertical, AmgiSpacing.xs)
                        .background(pagePalette.surface, in: Capsule())
                        .environment(\.palette, pagePalette)
                    }
                    if let minutes = summary.minutes {
                        StudyTimeLabel(minutes: minutes)
                    }
                }
            }
            StudyButton(
                title: summary.totalDue > 0 ? L("Begin session") : L("Nothing due"),
                isDisabled: summary.totalDue == 0,
                onTap: onBegin
            )
        }
    }
}

// MARK: - Previews

#if DEBUG

private let busySummary = StudySummaryData(
    totalDue: 55,
    newCount: 25,
    learnCount: 17,
    reviewCount: 13,
    todayLabel: "Today",
    subtitleLabel: "Wednesday · 3 decks due"
)

private let busyDecks: [StudyDeckRowData] = [
    StudyDeckRowData(id: 1, name: "한국어 · Vocab Typing",
                     newCount: 10, learnCount: 8, reviewCount: 7, isFiltered: false),
    StudyDeckRowData(id: 2, name: "ComputerScience",
                     newCount: 8, learnCount: 5, reviewCount: 4, isFiltered: false),
    StudyDeckRowData(id: 3, name: "Français",
                     newCount: 7, learnCount: 4, reviewCount: 2, isFiltered: false),
]

#Preview("Busy day") {
    NavigationStack {
        StudyLandingContent(
            state: .loaded(summary: busySummary, decks: busyDecks),
            onBeginSession: {},
            onSelectDeck: { _ in },
            onRefresh: {}
        )
    }
    .environment(\.palette, .vividLight)
}

#Preview("All done") {
    NavigationStack {
        StudyLandingContent(
            state: .loaded(
                summary: StudySummaryData(
                    totalDue: 0, newCount: 0, learnCount: 0, reviewCount: 0,
                    todayLabel: "Today", subtitleLabel: "Wednesday"
                ),
                decks: []
            ),
            onBeginSession: {},
            onSelectDeck: { _ in },
            onRefresh: {}
        )
    }
    .environment(\.palette, .vividLight)
}

#Preview("Loading") {
    NavigationStack {
        StudyLandingContent(
            state: .loading,
            onBeginSession: {},
            onSelectDeck: { _ in },
            onRefresh: {}
        )
    }
    .environment(\.palette, .vividLight)
}

#Preview("Empty") {
    NavigationStack {
        StudyLandingContent(
            state: .empty,
            onBeginSession: {},
            onSelectDeck: { _ in },
            onRefresh: {}
        )
    }
    .environment(\.palette, .vividLight)
}
#endif
