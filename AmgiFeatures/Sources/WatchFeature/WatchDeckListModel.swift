import AnkiClients
import AnkiKit
import AnkiSync
import Dependencies
import Foundation
import Observation
import os
import Theme

private let logger = Logger(subsystem: "com.amgiapp.AmgiApp", category: "WatchDeckList")

/// The watch's deck list: the visible rows, and the sync that fills them.
@Observable @MainActor
final class WatchDeckListModel {
    enum LoadState {
        case loading
        case loaded([DeckTreeNode])
        case failed
    }

    /// Plain `Hashable` rather than `@CasePathable` so the watch target
    /// doesn't have to link SwiftUINavigation.
    enum Destination: Hashable, Identifiable {
        case syncMenu
        case login

        var id: Self { self }
    }

    struct Row: Identifiable, Equatable {
        let deck: DeckInfo
        let name: String
        let depth: Int
        let hasChildren: Bool
        let isExpanded: Bool

        var id: DeckID { deck.id }
    }

    private(set) var state: LoadState = .loading
    private(set) var rows: [Row] = []
    private(set) var isSyncing = false
    var syncError: String?
    /// The server and the watch cannot be joined by a normal sync.
    var confirmsReplacing = false
    var destination: Destination?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.syncClient) private var syncClient
    @ObservationIgnored private var expanded: Set<DeckID> = []

    var isLoading: Bool {
        if case .loading = state { true } else { false }
    }

    func load() async {
        do {
            state = .loaded(try await deckClient.fetchTree())
        } catch {
            logger.error("Deck load error: \(error)")
            state = .failed
        }
        updateRows()
    }

    func toggle(_ id: DeckID) {
        if expanded.remove(id) == nil { expanded.insert(id) }
        updateRows()
    }

    func sync() async {
        await run(syncClient.sync)
    }

    /// Takes the server's cards in place of the watch's own.
    func replaceWithServer() async {
        await run { [syncClient] in try await syncClient.fullSync(.download, nil) }
    }

    private func run(_ work: () async throws -> Void) async {
        guard !isSyncing else { return }
        guard syncClient.account().canSync else {
            destination = .login
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await work()
            await load()
        } catch SyncError.fullSyncRequired {
            confirmsReplacing = true
        } catch SyncError.fullUploadRequired {
            syncError = L("The server has no cards yet. Sync your iPhone first.")
        } catch {
            logger.error("Sync error: \(error)")
            syncError = error.localizedDescription
        }
    }

    private func updateRows() {
        guard case .loaded(let tree) = state else { return rows = [] }
        rows = visibleRows(tree, depth: 0)
    }

    private func visibleRows(_ nodes: [DeckTreeNode], depth: Int) -> [Row] {
        nodes.flatMap { node in
            let isExpanded = expanded.contains(node.id)
            let row = Row(
                deck: node.asDeckInfo,
                name: node.name.trimmingCharacters(in: .whitespacesAndNewlines),
                depth: depth,
                hasChildren: !node.children.isEmpty,
                isExpanded: isExpanded
            )
            return [row] + (isExpanded ? visibleRows(node.children, depth: depth + 1) : [])
        }
    }
}
