//
//  Bootstrap.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

import AppCore
import AppShared
import Reader
import AnkiBackend
import AnkiClients
import Dependencies
import Foundation
import SyncFeature

/// The app's dependency bootstrap. Called once from the host's `App.init`.
public enum AmgiRoot {
    /// Set when the collection could not be opened at launch. Read by
    /// `RootView` to route to `StartupErrorView`, which clears it once a
    /// backup has been restored.
    @MainActor static var startupError: String? {
        get { startup.error }
        set { startup.error = newValue }
    }

    @Observable @MainActor
    final class Startup { var error: String? }
    @MainActor private static let startup = Startup()

    @MainActor
    public static func bootstrap() {
        AppSignpost.measure("Bootstrap") { bootstrapBody() }
    }

    @MainActor
    private static func bootstrapBody() {
        WordSpotlightController.shared.installNotificationDelegate()
        removeInterruptedImports()
        // Multi-profile bootstrap: migrate legacy single-collection layout
        // into the default profile, then open the selected profile's
        // collection.
        AccountStore.migrateLegacyCollectionIfNeeded()
        let activeProfile = AccountStore.shared.current

        // `try!` here turned any collection-open failure into a crash inside
        // init — on every launch, permanently, with no in-app recovery. A
        // corrupt collection.anki2, a schema written by a newer Anki, or a
        // full disk left the user with delete-and-reinstall as their only
        // option, which destroys the local collection. That state is exactly
        // what an interrupted full-download or import leaves behind.
        //
        // checkDatabase() is also gone from the launch path: it is one of the
        // longest blocking calls the engine has, and running it before the
        // first frame made cold launch scale with collection size. It remains
        // available as an explicit action in Settings > Maintenance.
        do {
            let backend = try AnkiBackend(preferredLangs: ["en"])
            prepareDependencies {
                $0.ankiBackend = backend
                $0.syncCoordinator = SyncCoordinator(backgroundRun: BackgroundRun())
                // Wire the Anki-backed concrete realization of the dictionary
                // engine's abstract config store. Keeps the engine package
                // (ReaderDictionary) free of Anki imports.
                $0.dictionaryConfigStore = AnkiBackedDictionaryConfigStore.makeStore()
            }
            @Dependency(\.collectionStore) var store
            // Queued before the caller of the write resumes on the main
            // actor, so a screen that reads the store next sees fresh cards.
            backend.onCardsChanged = { [store] in
                DispatchQueue.main.async { store.invalidateAll() }
            }
            // After the dependencies, so StartupErrorView can restore a backup
            // through them when this throws.
            try openCollection(for: activeProfile.id, in: AccountStore.collectionRoot, backend: backend)
            store.prefetchTree()
        } catch {
            CollectionLifecycle.shared.markUnavailable()
            startupError = error.localizedDescription
        }
    }

    /// An import that is killed halfway leaves its working files behind, and
    /// for a big deck those take gigabytes. Only files older than this launch
    /// go, so nothing in use is touched.
    @MainActor
    private static func removeInterruptedImports(launchedAt launch: Date = .now) {
        let folders = [
            FileManager.default.temporaryDirectory,
            AccountStore.collectionRoot.appendingPathComponent(AccountStore.shared.current.id, isDirectory: true),
        ]
        Task.detached(priority: .utility) {
            for folder in folders { ImportLeftovers.remove(in: folder, olderThan: launch) }
        }
    }
}
