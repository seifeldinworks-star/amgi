//
//  DeckDetailScreen.swift
//  UI
//
//  Created by Vladimir Gusev on 16.05.2026.
//

public import SwiftUI
import Theme

/// Pure presentation layer for the deck-detail screen. Holds no I/O —
/// drives entirely off `DeckDetailViewState`. The Container in AmgiApp
/// performs the data fetches and pipes a `DeckDetailViewData` in.
///
/// Composition top→bottom (matches `design/deck.jsx`):
///   • Hero — large title, subtitle (+ Custom Study chip) and StudyButton
///   • DeckDetailTile — NEW / LEARNING / REVIEW counts
///   • DeckFinishCard — while new cards are left
///   • DeckCustomStudyCard — filtered decks only (Rebuild / Empty)
///   • DeckSubdecksCard — if children
///   • heatmapSlot — Container-injected (R03)
///   • InsightsCard
public struct DeckDetailScreen<HeatmapSlot: View>: View {
    public enum Action: Equatable, Sendable {
        case retry
        case studyNow
        case rebuild
        case emptyDeck
        case customStudy
        case daysAWeek(Int)
        case subdeckSelected(DeckSubdeckRowData)
    }

    public let state: DeckDetailViewState
    public let heatmapSlot: () -> HeatmapSlot
    public let onAction: (Action) -> Void

    @Environment(\.palette) private var palette
    @State private var isHeroVisible = true

    public init(
        state: DeckDetailViewState,
        @ViewBuilder heatmapSlot: @escaping () -> HeatmapSlot,
        onAction: @escaping (Action) -> Void
    ) {
        self.state = state
        self.heatmapSlot = heatmapSlot
        self.onAction = onAction
    }

    public var body: some View {
        Group {
            if case .failed(let message) = state {
                ContentUnavailableView {
                    Label(L("Couldn't Load This Deck"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button(L("Try Again")) { onAction(.retry) }
                        .buttonStyle(AmgiPrimaryButtonStyle())
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        heroSection
                            .onScrollVisibilityChange(threshold: 0.2) { isHeroVisible = $0 }
                        statsSection
                        finishSection
                        customStudySection
                        subdecksSection
                        heatmapSection
                        insightsSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 32)
                }
            }
        }
        .background(palette.background.ignoresSafeArea())
        #if os(iOS)
        .toolbar {
            // The page already opens with the deck's name in large type.
            ToolbarItem(placement: .principal) {
                Text(loadedData?.title ?? "")
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .opacity(isHeroVisible ? 0 : 1)
                    .accessibilityHidden(isHeroVisible)
                    .animation(AmgiMotion.quick, value: isHeroVisible)
            }
        }
        #endif
    }

    private var loadedData: DeckDetailViewData? {
        guard case .loaded(let data) = state else { return nil }
        return data
    }

    // MARK: - Sections

    /// The deck's name and its study button, on the deck's own colour.
    private var heroSection: some View {
        let data = loadedData
        let color = data.flatMap { palette.deckColor($0.colorIndex) }
        return AmgiCard(background: color.map(AmgiCardBackground.filled) ?? .surface) {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                DeckHero(
                    title: data?.title ?? L("Deck name"),
                    subtitle: data?.subtitle ?? L("Last studied recently"),
                    isFiltered: data?.isFiltered ?? false
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .redacted(reason: data == nil ? .placeholder : [])
                if let minutes = data?.minutes, minutes > 0 {
                    StudyTimeLabel(minutes: minutes)
                }
                StudyButton(title: L("Study Now"), isDisabled: data?.isEmpty ?? true) { onAction(.studyNow) }
            }
        }
    }

    @ViewBuilder
    private var statsSection: some View {
        switch state {
        case .loading, .failed:
            DeckDetailTile(data: .zero)
                .redacted(reason: .placeholder)
        case .loaded(let data):
            DeckDetailTile(data: data.tileCounts)
        }
    }

    @ViewBuilder
    private var finishSection: some View {
        if let finish = loadedData?.finish {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader(L("Finish this deck"))
                DeckFinishCard(data: finish) { onAction(.daysAWeek($0)) }
            }
        }
    }

    @ViewBuilder
    private var customStudySection: some View {
        if case .loaded(let data) = state, data.isFiltered {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader(L("Custom study"))
                DeckCustomStudyCard(
                    isActionInFlight: data.isActionInFlight,
                    onRebuild: { onAction(.rebuild) },
                    onEmpty: { onAction(.emptyDeck) }
                )
            }
        } else if case .loaded(let data) = state, !data.isEmpty {
            Button { onAction(.customStudy) } label: {
                AmgiCard(cornerRadius: AmgiRadius.inset) {
                    HStack(spacing: AmgiSpacing.md) {
                        AmgiIconView(.bolt, size: 36)
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text("Custom Study", bundle: .module)
                                .amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                            Text("Forgotten cards, leeches, a tag, ahead or cram", bundle: .module)
                                .amgiFont(.caption).foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .amgiFont(.captionBold)
                            .foregroundStyle(palette.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.pressScale)
        }
    }

    @ViewBuilder
    private var subdecksSection: some View {
        if case .loaded(let data) = state, !data.subdecks.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader(L("Subdecks"))
                DeckSubdecksCard(rows: data.subdecks) { row in
                    onAction(.subdeckSelected(row))
                }
            }
        }
    }

    @ViewBuilder
    private var heatmapSection: some View {
        if case .loaded = state {
            heatmapSlot()
        }
    }

    @ViewBuilder
    private var insightsSection: some View {
        if case .loaded(let data) = state {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader(L("Insights"))
                InsightsCard(data: data.insights)
            }
        }
    }

    // MARK: - Row primitives

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .amgiFont(size: 12, weight: .semibold, tracking: 0.4)
            .textCase(.uppercase)
            .foregroundStyle(palette.textTertiary)
            .padding(.leading, 4)
            .padding(.top, 6)
    }
}

// MARK: - Previews

#if DEBUG
private let _krChildren: [DeckSubdeckRowData] = [
    DeckSubdeckRowData(id: 1, name: "Vocab Typing", fullName: "한국어::Vocab Typing", newCount: 20, learnCount: 0, reviewCount: 5, isFiltered: false),
    DeckSubdeckRowData(id: 2, name: "Cloze Grammar", fullName: "한국어::Cloze Grammar", newCount: 0, learnCount: 4, reviewCount: 9, isFiltered: false),
    DeckSubdeckRowData(id: 3, name: "Collocations", fullName: "한국어::Collocations", newCount: 0, learnCount: 14, reviewCount: 0, isFiltered: false),
    DeckSubdeckRowData(id: 4, name: "Manual Tags", fullName: "한국어::Manual Tags", newCount: 20, learnCount: 3, reviewCount: 3, isFiltered: false),
]

private let _krDefault = DeckDetailViewData(
    title: "한국어",
    subtitle: "Last studied today · 32-day streak",
    tileCounts: DeckDetailTileData(newCount: 20, learnCount: 93, reviewCount: 74),
    isFiltered: false,
    isEmpty: false,
    subdecks: _krChildren,
    insights: InsightsCardData(retention30dPercent: 86, avgCardsPerDay: 59, matureCards: 200),
    isActionInFlight: false,
    finish: .sample
)

private let _krFiltered = DeckDetailViewData(
    title: "한국어 (Filtered)",
    subtitle: "Last studied today · 32-day streak",
    tileCounts: DeckDetailTileData(newCount: 20, learnCount: 93, reviewCount: 74),
    isFiltered: true,
    isEmpty: false,
    subdecks: [],
    insights: InsightsCardData(retention30dPercent: 86, avgCardsPerDay: 59, matureCards: 200),
    isActionInFlight: false
)

private let _krEmpty = DeckDetailViewData(
    title: "한국어",
    subtitle: "No cards yet · Add some to start studying",
    tileCounts: .zero,
    isFiltered: false,
    isEmpty: true,
    subdecks: [],
    insights: .empty,
    isActionInFlight: false
)

#Preview("Default") {
    NavigationStack {
        DeckDetailScreen(
            state: .loaded(_krDefault),
            heatmapSlot: { EmptyView() },
            onAction: { _ in }
        )
    }
    .environment(\.palette, .vividLight)
}

#Preview("Filtered") {
    NavigationStack {
        DeckDetailScreen(
            state: .loaded(_krFiltered),
            heatmapSlot: { EmptyView() },
            onAction: { _ in }
        )
    }
    .environment(\.palette, .vividLight)
}

#Preview("Empty") {
    NavigationStack {
        DeckDetailScreen(
            state: .loaded(_krEmpty),
            heatmapSlot: { EmptyView() },
            onAction: { _ in }
        )
    }
    .environment(\.palette, .vividLight)
}

#Preview("Loading") {
    NavigationStack {
        DeckDetailScreen(
            state: .loading,
            heatmapSlot: { EmptyView() },
            onAction: { _ in }
        )
    }
    .environment(\.palette, .vividLight)
}

#Preview("Default — dark") {
    NavigationStack {
        DeckDetailScreen(
            state: .loaded(_krDefault),
            heatmapSlot: { EmptyView() },
            onAction: { _ in }
        )
    }
    .environment(\.palette, .vividDark)
    .preferredColorScheme(.dark)
}

#Preview("With heatmap slot") {
    NavigationStack {
        DeckDetailScreen(
            state: .loaded(_krDefault),
            heatmapSlot: {
                Rectangle()
                    .fill(Palette.vividLight.accentSoft)
                    .frame(height: 80)
                    .overlay { Text("heatmap (R03)").font(.caption).foregroundStyle(.secondary) }
            },
            onAction: { _ in }
        )
    }
    .environment(\.palette, .vividLight)
}
#endif
