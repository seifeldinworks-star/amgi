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
            let tree = try await store.tree()
            guard !tree.isEmpty else {
                contentState = .empty
                return
            }

            let dueDecks = tree.decksWithOwnCardsDue()
                .sorted { $0.counts.total > $1.counts.total }

            let deckRows = dueDecks.map { deck in
                let path = deck.name.components(separatedBy: "::")
                return StudyDeckRowData(
                    id: deck.id.rawValue,
                    name: path.last ?? deck.name,
                    parentPath: path.count > 1 ? path.dropLast().joined(separator: " › ") : nil,
                    newCount: deck.counts.newCount,
                    learnCount: deck.counts.learnCount,
                    reviewCount: deck.counts.reviewCount,
                    isFiltered: deck.isFiltered
                )
            }

            let counts = tree.flattened().topLevelCounts
            let deckCount = dueDecks.count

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
                subtitleLabel: subtitleLabel
            )

            contentState = .loaded(summary: summary, decks: deckRows)
        } catch is CancellationError {
            return
        } catch {
            Log.reader.error("Error loading: \(error)")
            contentState = .failed(error.localizedDescription)
        }
    }
}
