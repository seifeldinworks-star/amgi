//
//  FilteredSearch.swift
//  AnkiKit
//

/// Which cards a filtered deck takes, and what studying them there does.
public struct FilteredSearch: Equatable, Sendable {
    public enum Order: Sendable {
        case random, added, due, mostForgotten, leastLikelyRemembered
        /// For a search that is a list of cards (`cid:3,1,2`): shown as listed,
        /// also when the session goes on later. Cards in learning steps still
        /// come at their own times.
        case listed
    }

    public var search: String
    public var limit: Int
    public var order: Order
    /// Whether the answers count as reviews and move the cards' next dates.
    public var reschedules: Bool

    public init(search: String, limit: Int, order: Order, reschedules: Bool) {
        self.search = search
        self.limit = limit
        self.order = order
        self.reschedules = reschedules
    }
}

/// A session outside the daily plan, as in Anki's Custom Study.
public enum CustomStudy: Hashable, Sendable {
    /// Cards answered Again in the last days.
    case forgotten(days: Int)
    /// Cards that come due within the next days, without the ones due already.
    /// Anki takes those too, but it has no limit that a backlog could use up.
    case ahead(days: Int)
    /// New cards added in the last days, looked at without starting them.
    case preview(days: Int)
    /// Cards Anki marked as leeches.
    case leeches
    /// Cards with this tag, or a tag below it.
    case tag(String, CardState)
    /// Everything started, the weakest cards first.
    case cram

    public enum CardState: Hashable, Sendable, CaseIterable { case due, new, all }

    /// - Parameter deck: the full name of a deck, or nil for the whole collection.
    public func search(in deck: String?) -> String {
        let term: String = switch self {
        case .forgotten(let days): "rated:\(days):1"
        case .ahead(let days): "prop:due>0 prop:due<=\(days)"
        case .preview(let days): "is:new added:\(days)"
        case .leeches: "tag:leech"
        case .tag(let tag, .due): "is:due \(DeckSearch.tagTerm(tag))"
        case .tag(let tag, .new): "is:new \(DeckSearch.tagTerm(tag))"
        case .tag(let tag, .all): DeckSearch.tagTerm(tag)
        case .cram: "-is:new"
        }
        return deck.map { "\(term) \(DeckSearch.term($0))" } ?? term
    }

    /// The choices of Anki's desktop app: what is only practice leaves the
    /// schedule alone.
    public var reschedules: Bool {
        switch self {
        case .ahead, .leeches, .tag(_, .due), .tag(_, .new): true
        case .forgotten, .preview, .tag(_, .all), .cram: false
        }
    }

    private var order: FilteredSearch.Order {
        switch self {
        case .forgotten: .random
        case .ahead, .tag(_, .due): .due
        case .preview, .tag(_, .new): .added
        case .leeches: .mostForgotten
        case .tag(_, .all), .cram: .leastLikelyRemembered
        }
    }

    public func filtered(in deck: String?, limit: Int) -> FilteredSearch {
        FilteredSearch(search: search(in: deck), limit: limit, order: order, reschedules: reschedules)
    }
}
