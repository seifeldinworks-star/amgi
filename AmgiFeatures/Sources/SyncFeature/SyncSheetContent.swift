//
//  SyncSheetContent.swift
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
import Dependencies
import Sharing

// MARK: - Content

/// Pure render surface for the sync sheet — no `@Dependency`, no data
/// loading. Every dynamic value arrives as a `let`; every action is a
/// closure the Container fulfils.
struct SyncSheetContent: View {
    @Environment(\.palette) private var palette

    let state: SyncCoordinator.SyncState
    let account: SyncAccount
    let logEntries: [SyncLogEntry]
    let lastSyncedLabel: String
    let onDone: () -> Void
    let onChangeServer: () -> Void
    let onLogout: () -> Void
    let onStartSync: () -> Void
    let onFullSync: (SyncDirection) -> Void
    let onMerge: () -> Void

    /// Direction awaiting the user's "this cannot be undone" confirmation.
    @State private var pendingDestructiveChoice: SyncDirection?
    /// When the current sync began, so the waiting state can show elapsed
    /// time, also in the steps where the engine reports no progress.
    @State private var syncStartedAt: Date?

    private var isSyncing: Bool {
        switch state {
        case .syncing, .syncingMedia: true
        default: false
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    serverConfigSection
                    stateView
                        .padding(.vertical)
                    syncLogPanel
                    statusFooter
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(L("Sync"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Done")) { onDone() }
                }
            }
        }
        .onChange(of: isSyncing, initial: true) { _, syncing in
            syncStartedAt = syncing ? .now : nil
        }
    }

    @ViewBuilder
    private var stateView: some View {
        switch state {
        case .idle:
            idleView
        case .syncing(let message), .syncingMedia(let message):
            syncingView(message)
        case .success:
            successView
        case .error(let message):
            errorView(message)
        case .needsFullSync(let requirement):
            fullSyncChoiceView(requirement)
        case .notSetUp:
            notSetUpView
        }
    }

    @ViewBuilder
    private var serverConfigSection: some View {
        VStack(spacing: 8) {
            if let partner = account.mac ?? account.server {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.mac == nil ? L("Server") : L("Mac"))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                        Text(partner)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if account.mac == nil, let username = account.username {
                            Text(username)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Menu {
                        Button(L("Change Server")) { onChangeServer() }
                        Button(L("Logout"), role: .destructive) { onLogout() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(palette.textSecondary)
                    }
                    .accessibilityLabel(L("Account actions"))
                }
            }
        }
    }

    /// Not a spinner. `.idle` means nothing is happening, and
    /// `ProgressView("Preparing sync...")` sat here spinning forever saying
    /// otherwise.
    @ViewBuilder
    private var idleView: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 48))
                .foregroundStyle(palette.textSecondary)
            Text(lastSyncedLabel)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            Button(L("Sync Now")) { onStartSync() }
                .buttonStyle(AmgiPrimaryButtonStyle())
        }
    }

    @ViewBuilder
    private func syncingView(_ message: String) -> some View {
        VStack(spacing: 10) {
            ProgressView(message)
            if let syncStartedAt {
                Text(syncStartedAt, style: .timer)
                    .amgiFont(.caption, .monospaced)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityLabel(L("Sync running"))
            }
            // The sync is not tied to this sheet's lifetime, and users who
            // think it is sit and watch it.
            Text("You can close this. Syncing continues.", bundle: .module)
                .amgiFont(.micro)
                .foregroundStyle(palette.textTertiary)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var notSetUpView: some View {
        VStack(spacing: 12) {
            Image(systemName: "server.rack")
                .font(.system(size: 48))
                .foregroundStyle(palette.textSecondary)
            Text("Sync Is Not Set Up", bundle: .module)
                .amgiFont(.sectionHeading)
            Text(account.notice ?? L("Sync with Anki on your Mac or with a sync server."))
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            Button(L("Set Up Sync")) { onChangeServer() }
                .buttonStyle(AmgiPrimaryButtonStyle())
        }
    }

    @ViewBuilder
    private var syncLogPanel: some View {
        if !logEntries.isEmpty {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(logEntries) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(entry.timestamp, format: .dateTime.hour().minute().second())
                                    .amgiFont(.micro, .monospaced)
                                    .foregroundStyle(palette.textSecondary)
                                Text(entry.message)
                                    .amgiFont(.caption)
                                    .foregroundStyle(color(for: entry.level))
                            }
                            .id(entry.id)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: AmgiRadius.small))
                .onChange(of: logEntries.count) { _, _ in
                    if let last = logEntries.last {
                        withAnimation(AmgiMotion.standard) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusFooter: some View {
        if case .idle = state {} else {
            Text(lastSyncedLabel)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func fullSyncChoiceView(_ requirement: SyncFullSyncRequirement) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 48))
                .foregroundStyle(palette.warning)
            Text(requirement == .serverEmpty ? L("Ready to Upload") : L("Full Sync Required"))
                .amgiFont(.sectionHeading)
            Text(requirement.reason)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)

            if requirement == .serverEmpty {
                Button(L("Upload Collection")) { onFullSync(.upload) }
                    .buttonStyle(AmgiPrimaryButtonStyle())
            } else {
                reconcileChoices
            }
        }
        .confirmationDialog(
            pendingDestructiveChoice == .download ? L("Replace the cards on this device?") : L("This cannot be undone"),
            isPresented: Binding(
                get: { pendingDestructiveChoice != nil },
                set: { if !$0 { pendingDestructiveChoice = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDestructiveChoice
        ) { choice in
            Button(destructiveButtonLabel(choice), role: .destructive) {
                onFullSync(choice)
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { choice in
            Text(destructiveDialogMessage(choice))
        }
    }

    private var reconcileChoices: some View {
        VStack(spacing: 8) {
            Button {
                onMerge()
            } label: {
                VStack(spacing: 2) {
                    Label(L("Merge (combine both)"), systemImage: "arrow.triangle.merge")
                        .frame(maxWidth: .infinity)
                    Text("Keeps cards and reviews from both sides", bundle: .module)
                        .amgiFont(.micro)
                }
            }
            .buttonStyle(AmgiPrimaryButtonStyle())

            Button(role: .destructive) {
                pendingDestructiveChoice = .download
            } label: {
                VStack(spacing: 2) {
                    Label(L("Replace local with server"), systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                    Text("Local-only changes will be lost", bundle: .module)
                        .amgiFont(.micro)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                pendingDestructiveChoice = .upload
            } label: {
                VStack(spacing: 2) {
                    Label(L("Replace server with local"), systemImage: "arrow.up.circle")
                        .frame(maxWidth: .infinity)
                    Text("Server-only changes will be lost", bundle: .module)
                        .amgiFont(.micro)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private func destructiveButtonLabel(_ choice: SyncDirection) -> String {
        switch choice {
        case .download: return L("Replace Local")
        case .upload: return L("Replace Server")
        }
    }

    private func destructiveDialogMessage(_ choice: SyncDirection) -> String {
        switch choice {
        case .download:
            return L("The server's copy will replace the cards on this device. Ranvier first saves a copy of your cards in Settings > Backups. If that fails, nothing is downloaded.")
        case .upload:
            return L("The server's collection will be permanently overwritten with your local copy. Any cards or reviews that exist only on the server will be lost.")
        }
    }

    private var successView: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(palette.positive)
            Text("Synced", bundle: .module)
                .amgiFont(.sectionHeading)
        }
    }

    @ViewBuilder
    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(palette.warning)
            Text("Sync Failed", bundle: .module)
                .amgiFont(.sectionHeading)
            Text(message)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            Button(L("Retry")) { onStartSync() }
                .buttonStyle(AmgiPrimaryButtonStyle())
        }
    }

    func color(for level: SyncLogEntry.Level) -> Color {
        switch level {
        case .info: return palette.textPrimary
        case .warning: return palette.warning
        case .error: return palette.danger
        }
    }
}

#if DEBUG
#Preview("Success") {
    SyncSheetContent(
        state: .success,
        account: SyncAccount(server: "https://sync.example.com", username: "user", isSignedIn: true),
        logEntries: [],
        lastSyncedLabel: "Last synced yesterday",
        onDone: {},
        onChangeServer: {},
        onLogout: {},
        onStartSync: {},
        onFullSync: { _ in },
        onMerge: {}
    )
}

#Preview("Not set up") {
    SyncSheetContent(
        state: .notSetUp,
        account: SyncAccount(),
        logEntries: [],
        lastSyncedLabel: "Last synced yesterday",
        onDone: {},
        onChangeServer: {},
        onLogout: {},
        onStartSync: {},
        onFullSync: { _ in },
        onMerge: {}
    )
}

#Preview("Full sync required") {
    SyncSheetContent(
        state: .needsFullSync(.diverged),
        account: SyncAccount(server: "https://sync.example.com", username: "user", isSignedIn: true),
        logEntries: [],
        lastSyncedLabel: "Last synced yesterday",
        onDone: {},
        onChangeServer: {},
        onLogout: {},
        onStartSync: {},
        onFullSync: { _ in },
        onMerge: {}
    )
}
#endif
