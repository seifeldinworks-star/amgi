//
//  SyncSheet.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import UI
import SwiftUI
import Theme
import AppCore
import AnkiKit
import AnkiClients
import AnkiSync
import Dependencies
import Sharing

/// Container: owns the sync dependencies and the login/server-setup sheets.
/// Derives plain snapshots (endpoint, log entries, last-synced label) from the
/// engine and hands them to the pure `SyncSheetContent`, translating its
/// callbacks back into engine calls.
struct SyncSheet: View {
    @Binding var isPresented: Bool

    @Dependency(\.syncCoordinator) private var coordinator

    @State private var showServerSetup = false

    init(isPresented: Binding<Bool>) {
        _isPresented = isPresented
    }

    var body: some View {
        SyncSheetContent(
            state: coordinator.state,
            mac: KeychainHelper.loadMac()?.name,
            endpoint: KeychainHelper.loadEndpoint(),
            username: KeychainHelper.loadUsername(),
            logEntries: coordinator.logEntries,
            lastSyncedLabel: lastSyncedLabel,
            onDone: { isPresented = false },
            onChangeServer: { showServerSetup = true },
            onLogout: { coordinator.signOut(forgettingServer: false) },
            onStartSync: { Task { await coordinator.startOrSetUp() } },
            onFullSync: { direction in Task { await coordinator.confirmFullSync(direction: direction) } },
            onMerge: { Task { await coordinator.mergeFullSync() } }
        )
        .serverSetupSheet(isPresented: $showServerSetup) {
            Task { await coordinator.startOrSetUp() }
        }
        .onChange(of: coordinator.requiresLogin, initial: true) { _, needsLogin in
            if needsLogin { showServerSetup = true }
        }
    }

    private var lastSyncedLabel: String {
        guard let last = coordinator.lastSuccessfulSync else { return L("Never synced") }
        return L("Last synced \(last.formatted(.relative(presentation: .named)))")
    }
}
