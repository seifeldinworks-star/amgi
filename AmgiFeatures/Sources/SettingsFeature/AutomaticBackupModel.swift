//
//  AutomaticBackupModel.swift
//  SettingsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation

/// The numbers of backups to keep, which are part of the collection.
@Observable
@MainActor
final class AutomaticBackupModel {
    private(set) var limits: BackupLimits?
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.collectionClient) private var client
    @ObservationIgnored private let lifecycle: CollectionLifecycle
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(lifecycle: CollectionLifecycle = .shared) {
        self.lifecycle = lifecycle
    }

    func load() async {
        do {
            limits = try await lifecycle.access { _ in try await client.backupLimits() }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func set(_ limit: WritableKeyPath<BackupLimits, Int>, to value: Int) {
        guard var changed = limits else { return }
        changed[keyPath: limit] = value
        limits = changed
        let previous = saving
        // One after the other, so the number set last is the one that stays.
        saving = Task { [changed] in
            await previous?.value
            do {
                try await lifecycle.access { _ in try await client.setBackupLimits(changed) }
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func waitUntilSaved() async {
        await saving?.value
    }
}
