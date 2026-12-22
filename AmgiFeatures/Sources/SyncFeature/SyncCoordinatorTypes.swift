//
//  SyncCoordinatorTypes.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import AnkiSync
import Foundation
import Theme

struct SyncLogEntry: Identifiable, Sendable, Equatable {
    let id: UUID
    let timestamp: Date
    let message: String
    let level: Level

    enum Level: String, Sendable {
        case info
        case warning
        case error
    }

    init(id: UUID = UUID(), timestamp: Date = .now, message: String, level: Level = .info) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
        self.level = level
    }
}

enum SyncFullSyncRequirement: Sendable, Equatable {
    /// Both sides changed in a way a normal sync cannot join.
    case diverged
    /// Only this device has cards, so uploading is the one sensible choice.
    case serverEmpty

    var reason: String {
        switch self {
        case .diverged:
            L("Your local and server collections have diverged. Choose how to reconcile them. Merge is the safest option.")
        case .serverEmpty:
            L("Your server has no cards yet. Upload this device\u{2019}s collection to start syncing.")
        }
    }
}

extension MergeStep {
    var title: String {
        switch self {
        case .backup: L("Backing up your cards…")
        case .download: L("Downloading from the server…")
        case .combine: L("Combining the cards…")
        case .upload: L("Uploading the result…")
        }
    }
}
