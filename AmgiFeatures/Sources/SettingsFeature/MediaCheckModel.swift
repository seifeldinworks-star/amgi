//
//  MediaCheckModel.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 26.06.2026.
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Theme

/// Media-check I/O for the settings screen. Owns the `mediaClient`
/// dependency, the latest check result, the per-action busy flags, and the
/// action-alert state so the view carries no `@Dependency`; the view keeps
/// only the result-rendering layout.
@Observable
@MainActor
final class MediaCheckModel {
    var currentResult: MediaCheckResult?
    var isLoading = true
    var isTrashingUnused = false
    var isDeletingTrash = false
    var isRestoringTrash = false
    var actionMessage: String?
    var showActionAlert = false
    var actionFailed = false

    @ObservationIgnored @Dependency(\.mediaClient) private var mediaClient

    func runMediaCheck() async {
        isLoading = true
        let capturedClient = mediaClient
        do {
            let result = try await Task.detached {
                try await capturedClient.checkMedia()
            }.value
            currentResult = result
        } catch {
            actionMessage = error.localizedDescription
            actionFailed = true
            showActionAlert = true
        }
        isLoading = false
    }

    func trashUnused(filenames: [String]) async {
        await perform(\.isTrashingUnused, done: L("Files moved to trash")) { [mediaClient] in
            try await mediaClient.trashMediaFiles(filenames)
        }
    }

    func emptyTrash() async {
        await perform(\.isDeletingTrash, done: L("Trash emptied")) { [mediaClient] in
            try await mediaClient.emptyTrash()
        }
    }

    func restoreTrash() async {
        await perform(\.isRestoringTrash, done: L("Trash restored")) { [mediaClient] in
            try await mediaClient.restoreTrash()
        }
    }

    /// Runs `action`, checks the media again and reports how it went.
    private func perform(
        _ busy: ReferenceWritableKeyPath<MediaCheckModel, Bool>,
        done message: String,
        action: () async throws -> Void
    ) async {
        self[keyPath: busy] = true
        defer { self[keyPath: busy] = false }
        do {
            try await action()
        } catch {
            actionMessage = error.localizedDescription
            actionFailed = true
            showActionAlert = true
            return
        }
        // The files have changed, so the old result is wrong either way.
        currentResult = try? await mediaClient.checkMedia()
        actionMessage = message
        actionFailed = false
        showActionAlert = true
    }
}
