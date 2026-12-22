//
//  BackupView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import AppCore
import AppShared
import AnkiBackend
import AnkiServices
import Dependencies
import CasePaths
import SwiftNavigation
import SwiftUINavigation

/// Local `.colpkg` backups of the active profile's collection. Each backup
/// is a timestamped copy stored under `Documents/Backups for <profile>/`.
/// The user can create, restore, share (AirDrop / Files / Mail) and delete
/// them. Copies left by a failed sync merge are listed below.
struct BackupView: View {
    @Dependency(\.importExportService) private var importExportService
    let library: BackupLibrary

    @State private var backups: [BackupLibrary.Entry] = []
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
    }

    var body: some View {
        List {
            createSection
            if backups.isEmpty {
                emptySection
            } else {
                listSection(backups, title: L("Available backups"))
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
                    SettingsIconTile(systemImage: "externaldrive.badge.plus", tone: .accent)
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
        mergeCopies = BackupLibrary.interruptedMerges.entries()
    }

    func createBackup() async {
        isCreating = true
        defer { isCreating = false }
        do {
            try FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let timestamp = formatter.string(from: .now)
            let destURL = library.folder.appendingPathComponent("\(timestamp).colpkg")
            // Export through the engine rather than copying collection.anki2.
            // The collection is open in WAL mode, so a raw file copy captured
            // neither the -wal sidecar nor a checkpoint — the backup could be
            // a torn or stale snapshot that fails to open, discovered exactly
            // when the user needs it. .colpkg is also what Anki itself uses,
            // so these restore by import on desktop too.
            let outPath = destURL.path
            let service = importExportService
            try await backendOffload {
                try service.exportCollectionPackage(outPath, true)
            }
            loadBackups()
            destination = .success(L("Saved \(destURL.lastPathComponent)."))
        } catch {
            destination = .failure(error.localizedDescription)
        }
    }

    func deleteBackup(_ entry: BackupLibrary.Entry) {
        do {
            try FileManager.default.removeItem(at: entry.url)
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
            SettingsIconTile(systemImage: "clock.arrow.circlepath", tone: .mature)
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

    private var successMessage: String? {
        if case .success(let message) = destination { return message }
        return nil
    }

    private var failureMessage: String? {
        if case .failure(let message) = destination { return message }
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
            .alert(L("Backup saved"), isPresented: Binding($destination.success)) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text(successMessage ?? "")
            }
            .alert(L("Backup problem"), isPresented: Binding($destination.failure)) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text(failureMessage ?? "")
            }
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { BackupView(profileName: "Preview") }
}
#endif
