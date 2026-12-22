//
//  DeckTypes.swift
//  AnkiKit
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import Foundation

/// Server-prepared blank deck returned by `Request.newDeck`. Carries
/// the backend's default field values opaquely; consumers pair this
/// with `Request.addDeck(template:name:)` to persist.
public struct DeckTemplate: Sendable {
    package let bytes: Data
    package init(bytes: Data) { self.bytes = bytes }
}

public struct DeckInfo: Sendable, Equatable, Identifiable, Hashable {
    public let id: DeckID
    public var name: String
    public var counts: DeckCounts
    public var isFiltered: Bool

    public init(id: DeckID, name: String, counts: DeckCounts = .zero, isFiltered: Bool = false) {
        self.id = id
        self.name = name
        self.counts = counts
        self.isFiltered = isFiltered
    }
}

public struct DeckTreeNode: Sendable, Equatable, Identifiable {
    public let id: DeckID
    public var name: String
    public var fullName: String
    public var counts: DeckCounts
    public var isFiltered: Bool
    public var children: [DeckTreeNode]

    public init(
        id: DeckID,
        name: String,
        fullName: String,
        counts: DeckCounts = .zero,
        isFiltered: Bool = false,
        children: [DeckTreeNode] = []
    ) {
        self.id = id
        self.name = name
        self.fullName = fullName
        self.counts = counts
        self.isFiltered = isFiltered
        self.children = children
    }
}

public struct DeckCounts: Sendable, Equatable, Hashable {
    public var newCount: Int
    public var learnCount: Int
    public var reviewCount: Int

    public var total: Int { newCount + learnCount + reviewCount }

    public static let zero = DeckCounts(newCount: 0, learnCount: 0, reviewCount: 0)

    public init(newCount: Int, learnCount: Int, reviewCount: Int) {
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
    }
}

extension DeckTreeNode {
    /// Recursively walks the subtree rooted at `self`, returning a flat
    /// `DeckInfo` for every descendant. The receiver is not included —
    /// callers typically operate on the synthetic root's children.
    public func flattened() -> [DeckInfo] {
        var result: [DeckInfo] = []
        for child in children {
            result.append(child.asDeckInfo)
            result.append(contentsOf: child.flattened())
        }
        return result
    }

    fileprivate func decksWithOwnCardsDue() -> [DeckInfo] {
        guard counts.total > 0 else { return [] }
        let below = children.reduce(0) { $0 + $1.counts.total }
        return (counts.total > below ? [asDeckInfo] : []) + children.decksWithOwnCardsDue()
    }

    public var asDeckInfo: DeckInfo {
        DeckInfo(id: id, name: fullName, counts: counts, isFiltered: isFiltered)
    }

    /// Depth-first search by id over the subtree rooted at `self`.
    public func find(_ id: DeckID) -> DeckTreeNode? {
        if self.id == id { return self }
        for child in children {
            if let hit = child.find(id) { return hit }
        }
        return nil
    }
}

extension Array where Element == DeckTreeNode {
    /// Flattens every top-level node and its descendants into `[DeckInfo]`,
    /// using `fullName` for `DeckInfo.name`.
    public func flattened() -> [DeckInfo] {
        flatMap { node in [node.asDeckInfo] + node.flattened() }
    }

    /// The decks to list as due, each card counted once: a parent is left out
    /// when the decks below it already account for everything it has waiting,
    /// and so is everything under a parent that has reached its daily limit.
    public func decksWithOwnCardsDue() -> [DeckInfo] {
        flatMap { $0.decksWithOwnCardsDue() }
    }

    /// A number for the colour of the deck with this id: its top-level deck's
    /// place among them by age, so sorting, renaming and new decks leave the
    /// colours alone.
    public func colorIndex(of id: DeckID) -> Int {
        guard let top = first(where: { $0.find(id) != nil }) else { return 0 }
        return count { $0.id.rawValue < top.id.rawValue }
    }

    public var sortedByName: [DeckInfo] {
        flattened().sorted { $0.name < $1.name }
    }

    public func find(_ id: DeckID) -> DeckTreeNode? {
        for node in self {
            if let hit = node.find(id) { return hit }
        }
        return nil
    }
}

extension Array where Element == DeckInfo {
    public var topLevelCounts: DeckCounts {
        reduce(into: DeckCounts.zero) { total, deck in
            guard deck.isTopLevel else { return }
            total.newCount += deck.counts.newCount
            total.learnCount += deck.counts.learnCount
            total.reviewCount += deck.counts.reviewCount
        }
    }

    public var sortedByName: [DeckInfo] {
        sorted { $0.name < $1.name }
    }
}
