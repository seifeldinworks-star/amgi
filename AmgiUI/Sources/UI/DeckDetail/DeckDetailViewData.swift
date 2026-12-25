//
//  DeckDetailViewData.swift
//  UI
//
//  Created by Vladimir Gusev on 16.05.2026.
//

/// Pure DTO that drives `DeckDetailScreen`. The Container builds this from
/// `DeckInfo` + `DeckCounts` + `GraphsSnapshot` projections.
public struct DeckDetailViewData: Equatable, Sendable {
    public let title: String
    public let subtitle: String
    public let tileCounts: DeckDetailTileData
    public let isFiltered: Bool
    public let isEmpty: Bool
    public let subdecks: [DeckSubdeckRowData]
    public let insights: InsightsCardData
    public let isActionInFlight: Bool
    /// Which of the theme's deck colours this deck wears.
    public let colorIndex: Int
    /// How long the due cards should take; nil while nobody knows.
    public let minutes: Int?
    /// How long all its new cards will take; nil without any.
    public let finish: DeckFinishCardData?

    public init(
        title: String,
        subtitle: String,
        tileCounts: DeckDetailTileData,
        isFiltered: Bool,
        isEmpty: Bool,
        subdecks: [DeckSubdeckRowData],
        insights: InsightsCardData,
        isActionInFlight: Bool,
        colorIndex: Int = 0,
        minutes: Int? = nil,
        finish: DeckFinishCardData? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.tileCounts = tileCounts
        self.isFiltered = isFiltered
        self.isEmpty = isEmpty
        self.subdecks = subdecks
        self.insights = insights
        self.isActionInFlight = isActionInFlight
        self.colorIndex = colorIndex
        self.minutes = minutes
        self.finish = finish
    }
}

/// State envelope: counts/tree may still be loading while the
/// `DeckDetailScreen` should render skeleton chrome.
public enum DeckDetailViewState: Equatable, Sendable {
    case loading
    case failed(String)
    case loaded(DeckDetailViewData)
}
