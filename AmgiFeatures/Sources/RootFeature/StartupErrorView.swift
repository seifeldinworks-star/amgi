//
//  StartupErrorView.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

import AppCore
import AppShared
import Theme
import UI
import AnkiSync
import Foundation
import SwiftUI

/// Shown when the collection could not be opened at launch.
///
/// Exists so a damaged collection is recoverable in-app. Opening used to be
/// a `try!`, which turned a corrupt `collection.anki2` — the state an
/// interrupted full-download or import leaves behind — into a permanent
/// crash loop whose only remedy was delete-and-reinstall, destroying
/// whatever had not been synced. Restoring a backup comes first here;
/// deleting the collection is the last resort.
struct StartupErrorView: View {
    let message: String

    @Environment(\.palette) private var palette
    @State private var showResetConfirm = false
    @State private var didReset = false
    @State private var isResetting = false
    @State private var resetError: String?
    @State private var restoring: URL?
    @State private var showFilePicker = false

    private let backups = BackupLibrary
        .backups(profileName: AccountStore.shared.current.displayName)
        .entries()
        .filter(\.canRestore)

    var body: some View {
        VStack(spacing: AmgiSpacing.lg) {
            Image(systemName: "exclamationmark.triangle")
                .amgiFont(.displayHero)
                .foregroundStyle(palette.textSecondary)

            Text("Couldn't open your collection", bundle: .module)
                .amgiFont(.cardTitle)

            Text(message)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)

            if didReset {
                Text("Collection removed. Quit and reopen Anki Premium, then sync to restore your cards.", bundle: .module)
                    .amgiStatusText(.info, font: .caption)
                    .multilineTextAlignment(.center)
            } else {
                Menu(L("Restore a Backup")) {
                    ForEach(backups) { backup in
                        Button { restoring = backup.url } label: {
                            Text(verbatim: "\(backup.formattedDate), \(backup.fileSize)")
                        }
                    }
                    Button(L("Choose a File…"), systemImage: "folder") { showFilePicker = true }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isResetting)

                Text("If you sync, your cards are safe on the server and will come back after a reset.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)

                if let resetError {
                    Text(resetError)
                        .amgiStatusText(.danger, font: .caption)
                        .multilineTextAlignment(.center)
                }

                Button(L("Reset This Profile's Collection"), role: .destructive) {
                    showResetConfirm = true
                }
                .disabled(isResetting)
            }
        }
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .packageImport($restoring, onImported: openRestoredCollection)
        .deckImport(isPresented: $showFilePicker, onRefresh: openRestoredCollection)
        .themedRoot()
        .confirmationDialog(
            L("Reset this profile's collection?"),
            isPresented: $showResetConfirm,
            titleVisibility: .visible
        ) {
            Button(L("Delete Collection"), role: .destructive) { reset() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("Deletes the local collection and sync credentials for this profile. Other profiles are untouched.", bundle: .module)
        }
    }

    private func openRestoredCollection() {
        AmgiRoot.startupError = nil
    }

    private func reset() {
        guard !isResetting else { return }
        isResetting = true
        resetError = nil
        let profileID = AccountStore.shared.selectedID
        Task {
            defer { isResetting = false }
            do {
                try await CollectionTransition.live.recoverAtStartup(
                    profileID: profileID, clearCredentials: KeychainHelper.removeAll(forProfile:)
                )
                didReset = true
            } catch {
                resetError = error.localizedDescription
            }
        }
    }
}
