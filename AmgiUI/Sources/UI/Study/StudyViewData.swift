//
//  StudyViewData.swift
//  UI
//
//  Created by Vladimir Gusev on 15.05.2026.
//

import Foundation

// MARK: - DTOs (no AnkiKit / AnkiClients imports — pure view data)

/// Aggregate due-card counts for the Study summary.
public struct StudySummaryData: Equatable, Sendable {
    public let totalDue: Int
    public let newCount: Int
    public let learnCount: Int
    public let reviewCount: Int
    /// e.g. "Today"
    public let todayLabel: String
    /// e.g. "Wednesday · 4 decks due"
    public let subtitleLabel: String
    /// How long the due cards should take; nil while nobody knows.
    public let minutes: Int?

    public init(
        totalDue: Int,
        newCount: Int,
        learnCount: Int,
        reviewCount: Int,
        todayLabel: String,
        subtitleLabel: String,
        minutes: Int? = nil
    ) {
        self.minutes = minutes
        self.totalDue = totalDue
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
        self.todayLabel = todayLabel
        self.subtitleLabel = subtitleLabel
    }
}

/// A single deck row in the Study "Up Next" list.
public struct StudyDeckRowData: Identifiable, Equatable, Sendable {
    public let id: Int64
    /// The deck's own name, without its parents.
    public let name: String
    /// The parents, e.g. "AnKing › Step 2". Nil for a top-level deck.
    public let parentPath: String?
    public let newCount: Int
    public let learnCount: Int
    public let reviewCount: Int
    public let isFiltered: Bool
    /// Which of the theme's deck colours this deck wears.
    public let colorIndex: Int

    public init(
        id: Int64,
        name: String,
        parentPath: String? = nil,
        newCount: Int,
        learnCount: Int,
        reviewCount: Int,
        isFiltered: Bool,
        colorIndex: Int = 0
    ) {
        self.id = id
        self.name = name
        self.parentPath = parentPath
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
        self.isFiltered = isFiltered
        self.colorIndex = colorIndex
    }
}
