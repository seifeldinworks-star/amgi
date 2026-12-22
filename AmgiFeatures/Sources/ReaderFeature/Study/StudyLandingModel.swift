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

    private var pace: StudyPace?

    func load() async {
        await loadDecks()
        // The year of reviews is slow to read, and the decks do not wait for it.
        guard case .loaded = contentState, let year = try? await store.reviewYear() else { return }
        let pace = StudyPace(year.reviews)
        guard pace != self.pace, !Task.isCancelled else { return }
        self.pace = pace
        await loadDecks()
    }

    private func loadDecks() async {
        do {
            let tree = try await store.tree()
            guard !tree.isEmpty else {
                contentState = .empty
                return
            }

            let dueDecks = tree.decksWithOwnCardsDue()
                .sorted { $0.counts.total > $1.counts.total }

            let deckRows = dueDecks.map { deck in
                StudyDeckRowData(
                    id: deck.id.rawValue,
                    name: DeckName.last(deck.name),
                    parentPath: DeckName.parentPath(deck.name),
                    newCount: deck.counts.newCount,
                    learnCount: deck.counts.learnCount,
                    reviewCount: deck.counts.reviewCount,
                    isFiltered: deck.isFiltered,
                    colorIndex: tree.colorIndex(of: deck.id)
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
                subtitleLabel: subtitleLabel,
                minutes: pace?.minutes(for: counts)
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
