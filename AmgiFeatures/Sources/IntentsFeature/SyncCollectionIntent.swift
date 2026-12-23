//
//  SyncCollectionIntent.swift
//  IntentsFeature
//
//  Created by Vladimir Gusev on 19.09.2026.
//

import SyncFeature
public import AppIntents
import Dependencies
import Foundation

/// "Sync Ranvier" — a headless collection sync.
public struct SyncCollectionIntent: AppIntent {
    public init() {}

    public static let title: LocalizedStringResource = "Sync Collection"
    public static let description = IntentDescription(
        "Syncs your collection with the sync server.",
        categoryName: "Collection"
    )
    public static let openAppWhenRun = false

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            try await SyncIntentRunner.run()
        } catch {
            throw AmgiIntentError.syncFailed(error.localizedDescription)
        }
        return .result(dialog: "Synced.")
    }
}

enum SyncIntentRunner {
    static func run() async throws {
        @Dependency(\.syncCoordinator) var coordinator
        try await coordinator.runShortcut()
    }
}
