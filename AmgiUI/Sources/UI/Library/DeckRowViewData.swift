//
//  DeckRowViewData.swift
//  UI
//
//  Created by Vladimir Gusev on 15.05.2026.
//

import Foundation
import Theme

/// Anki-agnostic view data for a single Library deck row. Containers
/// map from their domain model (e.g. AnkiKit's `DeckTreeNode`) to this
/// type so UI doesn't link the Anki backend.
public struct DeckRowViewData: Identifiable, Equatable, Hashable, Sendable {
    public let id: Int64
    public let name: String        // last path segment, e.g. "한국어"
    public let fullName: String    // full path, e.g. "Languages::한국어"
    public let newCount: Int
    public let learnCount: Int
    public let reviewCount: Int
    public let isFiltered: Bool
    public let subdeckCount: Int
    /// Which of the theme's deck colours this deck wears.
    public let colorIndex: Int

    public init(
        id: Int64,
        name: String,
        fullName: String,
        newCount: Int,
        learnCount: Int,
        reviewCount: Int,
        isFiltered: Bool,
        subdeckCount: Int,
        colorIndex: Int = 0
    ) {
        self.id = id
        self.name = name
        self.fullName = fullName
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
        self.isFiltered = isFiltered
        self.subdeckCount = subdeckCount
        self.colorIndex = colorIndex
    }

    public var totalCount: Int { newCount + learnCount + reviewCount }

    /// "205 new", "3 learning", "76 to review": only the kinds that wait.
    var countParts: [String] {
        var parts: [String] = []
        if newCount > 0 { parts.append(L("\(newCount) new")) }
        if learnCount > 0 { parts.append(L("\(learnCount) learning")) }
        if reviewCount > 0 { parts.append(L("\(reviewCount) to review")) }
        return parts
    }
}
