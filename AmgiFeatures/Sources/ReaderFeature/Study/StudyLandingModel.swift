//
//  StudyLandingModel.swift
//  ReaderFeature
//
//  Created by Vladimir Gusev on 15.05.2026.
//

import OSLog
import AppCore
import AppShared
import UI
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme

/// Data loading for the study landing screen: the deck tree mapped to
/// `StudyLandingContent.State`. The Container keeps only its navigation
/// callback and load-task lifecycle.
@Observable
@MainActor
final class StudyLandingModel {
    var contentState: StudyLandingContent.State = .loading

    @ObservationIgnored @Dependency(\.collectionStore) private var store

    func load() async {
        do {
            // 1. Deck tree → flatten → filter due > 0 → sort desc
            let tree = try await store.tree()
            guard !tree.isEmpty else {
                contentState = .empty
                return
            }

            let allDecks: [DeckInfo] = tree.flattened()
            let dueDecks = allDecks
                .filter { $0.counts.total > 0 }
                .sorted { $0.counts.total > $1.counts.total }

            let deckRows = dueDecks.map { deck in
                StudyDeckRowData(
                    id: deck.id.rawValue,
                    name: deck.name,
                    totalDue: deck.counts.total,
                    newCount: deck.counts.newCount,
                    learnCount: deck.counts.learnCount,
                    reviewCount: deck.counts.reviewCount,
                    isFiltered: deck.isFiltered
                )
            }

            let counts = allDecks.topLevelCounts
            let deckCount = dueDecks.count

            // 3. Build subtitle label from current weekday + deck count
            let weekday = Date().formatted(.dateTime.weekday(.wide))
            let subtitleLabel: String
            if deckCount == 0 {
                subtitleLabel = weekday
            } else {
                subtitleLabel = L("\(weekday) · \(deckCount) decks due")
            }

            let summary = StudySummaryData(
                totalDue: counts.total,
                newCount: counts.newCount,
                learnCount: counts.learnCount,
                reviewCount: counts.reviewCount,
                todayLabel: L("Today"),
                subtitleLabel: subtitleLabel,
                deckCount: deckCount
            )

            contentState = .loaded(summary: summary, decks: deckRows)
        } catch is CancellationError {
            return
        } catch {
            Log.reader.error("Error loading: \(error)")
            contentState = .empty
        }
    }
}
