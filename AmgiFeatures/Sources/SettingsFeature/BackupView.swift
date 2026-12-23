//
//  BackupView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import UI
import AppCore
import AppShared
import AnkiClients
import Dependencies
import CasePaths
import Sharing
import SwiftNavigation
import SwiftUINavigation

/// Local `.colpkg` backups of the active profile's collection. Each backup
/// is a timestamped copy stored under `Documents/Backups for <profile>/`.
/// The user can create, restore, share (AirDrop / Files / Mail) and delete
/// them. The backups the app makes by itself and copies left by a failed sync
/// merge are listed below.
struct BackupView: View {
    @Dependency(\.importExportClient) private var importExport
    let library: BackupLibrary
    private let automaticLibrary: BackupLibrary

    @Shared(.automaticBackups) private var interval

    @State private var backups: [BackupLibrary.Entry] = []
    @State private var automaticBackups: [BackupLibrary.Entry] = []
    @State private var mergeCopies: [BackupLibrary.Entry] = []
    @State private var restoring: URL?
    @State private var isCreating = false
    @State private var destination: Destination?

    /// One axis for all three alerts. As three flag+payload pairs these could
    /// encode states the screen can't render — a raised flag with no message,
    /// or success and error asking to show at once.
    @CasePathable
    enum Destination {
        case confirmDelete(BackupLibrary.Entry)
        case success(String)
        case failure(String)
    }

    @Environment(\.palette) private var palette

    init(profileName: String) {
        library = .backups(profileName: profileName)
        automaticLibrary = .automatic(profileName: profileName)
    }

    var body: some View {
        List {
            createSection
            automaticSection
            if backups.isEmpty, automaticBackups.isEmpty { emptySection }
            if !backups.isEmpty {
                listSection(backups, title: L("Available backups"))
            }
            if !automaticBackups.isEmpty {
                listSection(automaticBackups, title: L("Automatic backups"))
            }
            if !mergeCopies.isEmpty {
                listSection(mergeCopies, title: L("Saved before a merge that failed"))
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .navigationTitle(L("Backups"))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BackupAlerts(destination: $destination, onDelete: deleteBackup))
        .packageImport($restoring, onImported: loadBackups)
        .task { loadBackups() }
    }

    private var createSection: some View {
        Section {
            Button {
                Task { await createBackup() }
            } label: {
                HStack(spacing: AmgiSpacing.md) {
                    SettingsIcon(systemImage: "externaldrive.badge.plus")
                    Text(isCreating ? "Creating backup…" : "Create backup now", bundle: .module)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                    Spacer(minLength: AmgiSpacing.sm)
                    if isCreating { ProgressView() }
                }
            }
            .disabled(isCreating)
            .listRowBackground(palette.surfaceElevated)
        } footer: {
            Text("Backups live in this device's Documents folder for the current profile. Use Share to copy a backup to Files, iCloud Drive, or another device.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var automaticSection: some View {
        Section {
            NavigationLink {
                AutomaticBackupView(library: automaticLibrary)
            } label: {
                HStack(spacing: AmgiSpacing.md) {
                    SettingsIcon(systemImage: "clock.arrow.2.circlepath")
                    Text("Automatic backups", bundle: .module)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                    Spacer(minLength: AmgiSpacing.sm)
                    Text(interval.title)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .listRowBackground(palette.surfaceElevated)
        } footer: {
            if let failure = AutomaticBackup.shared.failure {
                Text("The last automatic backup failed: \(failure)", bundle: .module)
                    .amgiStatusText(.danger, font: .caption)
            }
        }
    }

    private var emptySection: some View {
        Section {
            Text("No backups yet. Use “Create backup now” above to make one.", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, AmgiSpacing.sm)
                .listRowBackground(palette.surfaceElevated)
        }
    }

    private func listSection(_ entries: [BackupLibrary.Entry], title: String) -> some View {
        Section {
            ForEach(entries) { entry in
                BackupRow(entry: entry, accent: palette.accent) { restoring = entry.url }
                    .listRowBackground(palette.surfaceElevated)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            destination = .confirmDelete(entry)
                        } label: {
                            Label(L("Delete"), systemImage: "trash")
                        }
                    }
            }
        } header: {
            SettingsListHeader(title)
        }
    }

    // MARK: - Filesystem
}

private extension BackupView {
    func loadBackups() {
        backups = library.entries()
        automaticBackups = automaticLibrary.entries()
        mergeCopies = BackupLibrary.interruptedMerges.entries()
    }

    func createBackup() async {
        isCreating = true
        defer { isCreating = false }
        do {
            let file = try await CollectionLifecycle.shared.access { _ in try await library.create(with: importExport) }
            loadBackups()
            destination = .success(L("Saved \(file.lastPathComponent)."))
        } catch {
            destination = .failure(error.localizedDescription)
        }
    }

    func deleteBackup(_ entry: BackupLibrary.Entry) {
        do {
            try library.delete(entry)
        } catch {
            destination = .failure(error.localizedDescription)
        }
        loadBackups()
    }
}

private struct BackupRow: View {
    let entry: BackupLibrary.Entry
    let accent: Color
    let onRestore: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            SettingsIcon(systemImage: "clock.arrow.circlepath")
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(entry.formattedDate)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                Text(entry.fileSize)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if entry.canRestore {
                Button(L("Restore"), action: onRestore)
                    .amgiFont(.body)
                    .foregroundStyle(accent)
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L("Restore backup from \(entry.formattedDate)"))
            }
            ShareLink(item: entry.url) {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Share backup from \(entry.formattedDate)"))
        }
    }
}

private struct BackupAlerts: ViewModifier {
    @Binding var destination: BackupView.Destination?
    let onDelete: (BackupLibrary.Entry) -> Void

    private var pendingDelete: BackupLibrary.Entry? {
        if case .confirmDelete(let entry) = destination { return entry }
        return nil
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                L("Delete backup?"),
                isPresented: Binding($destination.confirmDelete),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { entry in
                Button(L("Delete"), role: .destructive) { onDelete(entry) }
                Button(L("Cancel"), role: .cancel) {}
            } message: { entry in
                Text("Delete the backup from \(entry.formattedDate)?", bundle: .module)
            }
            .messageAlert(L("Backup saved"), message: $destination.success)
            .messageAlert(L("Backup problem"), message: $destination.failure)
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { BackupView(profileName: "Preview") }
}
#endif
