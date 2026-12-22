//
//  StudyViewData.swift
//  UI
//
//  Created by Vladimir Gusev on 15.05.2026.
//

import Foundation

// MARK: - DTOs (no AnkiKit / AnkiClients imports — pure view data)

/// Aggregate due-card counts for the Study summary ring.
public struct StudySummaryData: Equatable, Sendable {
    public let totalDue: Int
    public let newCount: Int
    public let learnCount: Int
    public let reviewCount: Int
    /// e.g. "Today"
    public let todayLabel: String
    /// e.g. "Wednesday · 4 decks due"
    public let subtitleLabel: String
    /// Number of decks with cards due — used by ring's "across N decks" subline.
    public let deckCount: Int

    public init(
        totalDue: Int,
        newCount: Int,
        learnCount: Int,
        reviewCount: Int,
        todayLabel: String,
        subtitleLabel: String,
        deckCount: Int
    ) {
        self.totalDue = totalDue
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
        self.todayLabel = todayLabel
        self.subtitleLabel = subtitleLabel
        self.deckCount = deckCount
    }
}

/// A single deck row in the Study "Up Next" list.
public struct StudyDeckRowData: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let name: String
    public let totalDue: Int
    public let newCount: Int
    public let learnCount: Int
    public let reviewCount: Int
    public let isFiltered: Bool

    public init(
        id: Int64,
        name: String,
        totalDue: Int,
        newCount: Int,
        learnCount: Int,
        reviewCount: Int,
        isFiltered: Bool
    ) {
        self.id = id
        self.name = name
        self.totalDue = totalDue
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
        self.isFiltered = isFiltered
    }
}
