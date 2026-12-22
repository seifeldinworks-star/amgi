//
//  ProfileSwitching.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

import AppCore
import AppShared
import AnkiBackend
import Dependencies
import Foundation
import Theme
import SyncFeature

/// Opens the collection of a profile. Shared by the bootstrap and in-app profile switching.
func openCollection(for profileID: String, in root: URL, backend: AnkiBackend) throws {
    try AppSignpost.measure("OpenCollection") {
        let ankiDir = try CollectionFiles.directory(in: root, profileID: profileID)
        try backend.openCollection(in: ankiDir)
    }
}

/// In-app profile switch: cancels any running sync, swaps the open collection
/// on the shared backend, flips the scoping anchor (sync prefs + keychain
/// identity), resets sync state, and refreshes widgets.
@MainActor
func switchProfile(to account: AmgiAccount) async {
    let store = AccountStore.shared
    @Dependency(\.ankiBackend) var backend
    @Dependency(\.syncCoordinator) var syncCoordinator

    do {
        _ = try await CollectionTransition.live.switchProfile(
            from: store.selectedID, to: account.id,
            // Off the main thread: a big collection takes seconds to open.
            close: { [backend] in try await backendOffload { try backend.closeCollection() } },
            open: { [backend] id in
                let root = AccountStore.collectionRoot
                try await backendOffload { try openCollection(for: id, in: root, backend: backend) }
            },
            commit: {
                store.select(account)
                store.switchFailure = nil
                syncCoordinator.resetForProfileSwitch()
            }
        )
    } catch CollectionTransition.Failure.rollback {
        store.switchFailure = L("""
            Couldn't open either profile's collection. Quit and reopen \
            Anki Premium. If that doesn't help, reset the collection from \
            Settings > Maintenance.
            """)
    } catch {
        store.switchFailure = error.localizedDescription
    }
}
