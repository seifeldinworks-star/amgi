//
//  TodayDecks.swift
//  AppCore
//

public import AnkiKit
public import Foundation

/// The decks whose cards count as due today. All of them do until the user
/// turns some off, so a new deck is never missed.
public struct TodayDecks: Equatable, Sendable {
    public enum State: Sendable {
        case on, partly, off
    }

    /// Each one is off with everything below it.
    private var off: Set<DeckID> = []

    public init() {}

    public var isEveryDeckOn: Bool { off.isEmpty }

    /// Whether the deck and the decks below it are on. Those above it are for
    /// the caller to check.
    public func state(of deck: DeckTreeNode) -> State {
        if off.contains(deck.id) { return .off }
        let below = Set(deck.children.map(state(of:)))
        if below.isEmpty || below == [.on] { return .on }
        return below == [.off] ? .off : .partly
    }

    // MARK: - Choosing

    /// Turns a deck on or off with everything below it.
    public mutating func turn(_ deck: DeckID, on isOn: Bool, in tree: [DeckTreeNode]) {
        guard isOn else {
            off.insert(deck)
            return
        }
        var level = tree
        while let node = level.first(where: { $0.find(deck) != nil }) {
            let wasOff = off.remove(node.id) != nil
            guard node.id != deck else {
                off.subtract(node.flattened().map(\.id))
                return
            }
            // Only the way down to the deck comes on, not its neighbours.
            if wasOff { off.formUnion(node.children.map(\.id)) }
            level = node.children
        }
    }

    public mutating func turnAll(on isOn: Bool, in tree: [DeckTreeNode]) {
        off = isOn ? [] : Set(tree.map(\.id))
    }

    // MARK: - What is due

    /// The decks to study, each with everything below it. Studying a deck always
    /// brings its subdecks, so one with a subdeck turned off is not among them,
    /// only the subdecks that are left.
    public func decks(in tree: [DeckTreeNode]) -> [DeckTreeNode] {
        tree.flatMap { deck -> [DeckTreeNode] in
            switch state(of: deck) {
            case .on: [deck]
            case .partly: decks(in: deck.children)
            case .off: []
            }
        }
    }

    /// Those with cards waiting. A deck that has reached its daily limit holds
    /// back the ones below it.
    public func dueDecks(in tree: [DeckTreeNode]) -> [DeckTreeNode] {
        tree.filter { $0.counts.total > 0 }.flatMap { deck -> [DeckTreeNode] in
            switch state(of: deck) {
            case .on: [deck]
            case .partly: dueDecks(in: deck.children)
            case .off: []
            }
        }
    }

    public func counts(in tree: [DeckTreeNode]) -> DeckCounts {
        tree.reduce(into: .zero) { total, deck in
            let counts: DeckCounts
            switch state(of: deck) {
            case .on: counts = deck.counts
            case .off: return
            case .partly:
                let below = self.counts(in: deck.children)
                // The daily limits of the deck hold for the ones below it.
                counts = DeckCounts(
                    newCount: min(below.newCount, deck.counts.newCount),
                    learnCount: min(below.learnCount, deck.counts.learnCount),
                    reviewCount: min(below.reviewCount, deck.counts.reviewCount)
                )
            }
            total.newCount += counts.newCount
            total.learnCount += counts.learnCount
            total.reviewCount += counts.reviewCount
        }
    }

    /// The full names of the decks whose own cards do not count.
    public func namesLeftOut(in tree: [DeckTreeNode]) -> Set<String> {
        guard !off.isEmpty else { return [] }
        let on = Set(decks(in: tree).flattened().map(\.id))
        return Set(tree.flattened().filter { !on.contains($0.id) }.map(\.name))
    }

    // MARK: - Saving

    private static func key(_ profileID: String) -> String { "todayDecksOff.\(profileID)" }

    /// Each profile has its own decks.
    public static func load(profileID: String = ProfileScope.current(), from defaults: UserDefaults = .standard) -> Self {
        var decks = Self()
        decks.off = Set((defaults.array(forKey: key(profileID)) as? [Int64] ?? []).map { DeckID($0) })
        return decks
    }

    public func save(profileID: String = ProfileScope.current(), to defaults: UserDefaults = .standard) {
        if off.isEmpty {
            defaults.removeObject(forKey: Self.key(profileID))
        } else {
            defaults.set(off.map(\.rawValue).sorted(), forKey: Self.key(profileID))
        }
    }
}
