//
//  CustomStudyModel.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import Observation
import OSLog
import Theme

/// What to study outside the daily plan, and how many cards that is.
@Observable
@MainActor
final class CustomStudyModel {
    enum Mode: Hashable, CaseIterable {
        case forgotten, ahead, preview, leeches, tag, cram

        var usesDays: Bool { self == .forgotten || self == .ahead || self == .preview }
    }

    static let limits = [10, 20, 50, 100, 200, 500]
    static let days = 1...30

    /// Nil studies the whole collection.
    let deck: DeckInfo?

    var mode = Mode.forgotten
    var forgottenDays = 1
    var aheadDays = 3
    var previewDays = 7
    var tag: String?
    var tagState = CustomStudy.CardState.due
    var limit = 50
    /// Anki suspends a leech, and a suspended card cannot be studied.
    var bringsBackLeeches = false

    private(set) var tags: [String] = []
    private var counts: [CustomStudy: Int] = [:]
    private(set) var suspendedLeeches: Int?
    private(set) var isStarting = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.tagClient) private var tagClient

    init(deck: DeckInfo?) { self.deck = deck }

    static var sessionName: String { L("Custom Study Session") }

    /// Nil for a tag that is not chosen yet.
    func study(_ mode: Mode) -> CustomStudy? {
        switch mode {
        case .forgotten: .forgotten(days: forgottenDays)
        case .ahead: .ahead(days: aheadDays)
        case .preview: .preview(days: previewDays)
        case .leeches: .leeches
        case .tag: tag.map { .tag($0, tagState) }
        case .cram: .cram
        }
    }

    /// Everything the numbers of cards depend on.
    var asked: [CustomStudy?] { Mode.allCases.map(study) }

    /// Nil until they are counted.
    func count(of mode: Mode) -> Int? { study(mode).flatMap { counts[$0] } }

    /// How many cards the session would have.
    var sessionSize: Int {
        let found = (count(of: mode) ?? 0) + (mode == .leeches && bringsBackLeeches ? suspendedLeeches ?? 0 : 0)
        return min(limit, found)
    }

    func loadTags() async {
        tags = (try? await tagClient.getAllTags())?.sorted { $0.localizedStandardCompare($1) == .orderedAscending } ?? []
    }

    /// Counts what was not counted yet.
    func count() async {
        for study in asked.compactMap(\.self) where counts[study] == nil {
            guard let found = try? await cardClient.search(Self.available(study.search(in: deck?.name))) else { continue }
            guard !Task.isCancelled else { return }
            counts[study] = found.count
        }
        if suspendedLeeches == nil {
            suspendedLeeches = try? await cardClient.search(suspendedLeechSearch).count
        }
    }

    private var suspendedLeechSearch: String { CustomStudy.leeches.search(in: deck?.name) + " is:suspended" }

    /// The engine leaves out what cannot be studied, and cards that already sit
    /// in another filtered deck.
    static func available(_ search: String) -> String {
        "(\(search)) -is:suspended -is:buried (-deck:filtered or \(DeckSearch.term(sessionName)))"
    }

    /// Returns the deck to study, or nil after an error.
    func start() async -> DeckID? {
        guard let study = study(mode) else { return nil }
        isStarting = true
        defer { isStarting = false }
        do {
            if mode == .leeches, bringsBackLeeches {
                let suspended = try await cardClient.search(suspendedLeechSearch)
                if !suspended.isEmpty { try await cardClient.unsuspend(suspended) }
            }
            return try await deckClient.buildFilteredDeck(Self.sessionName, study.filtered(in: deck?.name, limit: limit))
        } catch {
            Log.decks.error("Custom study failed: \(error)")
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
