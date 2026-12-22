//
//  WriteWidgetSnapshot.swift
//  AppShared
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import OSLog
import AppCore
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme
import WidgetKit

@MainActor
package func invalidateWidgetSnapshots() throws {
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
    try WidgetSnapshotStore.shared?.invalidate()
    WidgetCenter.shared.reloadAllTimelines()
}

@MainActor
public func writeWidgetSnapshot() async {
    // The host's lifecycle hooks also fire when it hosts a test bundle.
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
          let store = WidgetSnapshotStore.shared else { return }
    await writeWidgetSnapshot(lifecycle: .shared, store: store) {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

@MainActor
func writeWidgetSnapshot(
    lifecycle: CollectionLifecycle, store: WidgetSnapshotStore, reload: () -> Void
) async {
    try? await lifecycle.access { token in
        await writeWidgetSnapshot(token, lifecycle: lifecycle, store: store, reload: reload)
    }
}

@MainActor
private func writeWidgetSnapshot(
    _ token: CollectionLifecycle.Token, lifecycle: CollectionLifecycle, store: WidgetSnapshotStore, reload: () -> Void
) async {
    @Dependency(\.deckClient) var deckClient
    @Dependency(\.statsClient) var statsClient

    do {
        let owner = try store.activate(profileID: token.profileID)
        defer { if lifecycle.current == token { reload() } }
        let decks: [DeckInfo] = try await deckClient.fetchAll()
        guard lifecycle.current == token else { return }
        defer {
            if lifecycle.current == token {
                store.removeSnapshots(notIn: Set([0] + decks.map(\.id.rawValue)), owner: owner)
            }
        }

        let graphs = try await statsClient.fetchGraphs("", StreakCalculator.window)
        guard lifecycle.current == token else { return }

        let streak = StreakCalculator.streak(reviews: graphs.reviews.count)
        let lastSevenDays = StreakCalculator.lastNDaysTotals(
            reviews: graphs.reviews.count, days: 7
        )

        let reviewedToday = graphs.today.answerCount
        let now = Date()
        let rolloverHour = graphs.rolloverHour
        let dayZero = AnkiDay.start(of: now, rolloverHour: rolloverHour)

        // All-decks aggregate (deckId = 0).
        let counts = decks.topLevelCounts
        let aggregateBase = WidgetSnapshot.DayCounts(
            newCount: counts.newCount,
            learnCount: counts.learnCount,
            reviewCount: counts.reviewCount
        )
        let allDecksSnapshot = WidgetSnapshot(
            deckId: 0,
            deckName: L("All Decks"),
            newCount: aggregateBase.newCount,
            learnCount: aggregateBase.learnCount,
            reviewCount: aggregateBase.reviewCount,
            reviewedToday: reviewedToday,
            streak: streak,
            lastSevenDays: lastSevenDays,
            snapshotDate: now,
            forecast: WidgetSnapshot.Forecast(
                rolloverHour: rolloverHour,
                dayZero: dayZero,
                days: forecastDays(base: aggregateBase, futureDue: graphs.futureDue.futureDue),
                futureDue: graphs.futureDue.futureDue
            )
        )

        // Each deck needs its own future-due histogram, and the engine gives
        // one deck per call, so they are read once per Anki day. A deck whose
        // histogram could not be read has no forecast.
        var futureDue = await storedFutureDue(
            of: decks, in: store, rolloverHour: rolloverHour, dayZero: dayZero
        )
        for deck in decks where futureDue[deck.id] == nil {
            futureDue[deck.id] = (try? await statsClient.fetchGraphs(deckSearch(deck.name), 1))?
                .futureDue.futureDue
            guard lifecycle.current == token else { return }
        }

        let snapshots = decks.map { deck in
            let base = WidgetSnapshot.DayCounts(
                newCount: deck.counts.newCount,
                learnCount: deck.counts.learnCount,
                reviewCount: deck.counts.reviewCount
            )
            return WidgetSnapshot(
                deckId: deck.id.rawValue,
                deckName: deck.name,
                newCount: base.newCount,
                learnCount: base.learnCount,
                reviewCount: base.reviewCount,
                reviewedToday: reviewedToday,
                streak: streak,
                lastSevenDays: lastSevenDays,
                snapshotDate: now,
                forecast: futureDue[deck.id].map {
                    WidgetSnapshot.Forecast(
                        rolloverHour: rolloverHour,
                        dayZero: dayZero,
                        days: forecastDays(base: base, futureDue: $0),
                        futureDue: $0
                    )
                }
            )
        }
        try await write([allDecksSnapshot] + snapshots, to: store, owner: owner)
    } catch {
        Log.widget.error("Failed: \(error)")
    }
}

/// The histograms written earlier in the same Anki day.
@concurrent
private func storedFutureDue(
    of decks: [DeckInfo], in store: WidgetSnapshotStore, rolloverHour: Int, dayZero: Date
) async -> [DeckID: [Int: Int]] {
    decks.reduce(into: [:]) { found, deck in
        guard let forecast = store.read(deckId: deck.id.rawValue)?.forecast,
              forecast.rolloverHour == rolloverHour, forecast.dayZero == dayZero else { return }
        found[deck.id] = forecast.futureDue
    }
}

/// One file per deck, which is too much for the main thread. A profile switch
/// takes the ownership away and waits for this to end.
@concurrent
private func write(_ snapshots: [WidgetSnapshot], to store: WidgetSnapshotStore, owner: UUID) async throws {
    for snapshot in snapshots { try store.write(snapshot, owner: owner) }
}

/// Due counts for the write day plus the next `horizon` Anki-days, assuming
/// no reviews happen in between: unfinished learn/review cards carry over,
/// and each day adds its future-due bucket.
private func forecastDays(
    base: WidgetSnapshot.DayCounts,
    futureDue: [Int: Int],
    horizon: Int = 7
) -> [WidgetSnapshot.DayCounts] {
    var days = [base]
    var carriedReviews = base.learnCount + base.reviewCount
    for day in 1...horizon {
        carriedReviews += futureDue[day] ?? 0
        // ponytail: future newCount = today's remaining new; ignores the
        // daily new-limit reset. Upgrade path: surface the deck's new/day
        // limit through DeckInfo if the approximation ever bothers anyone.
        days.append(WidgetSnapshot.DayCounts(
            newCount: base.newCount,
            learnCount: 0,
            reviewCount: carriedReviews
        ))
    }
    return days
}

/// Anki search string matching one deck (and its subdecks) by name.
private func deckSearch(_ name: String) -> String {
    DeckSearch.term(name)
}
