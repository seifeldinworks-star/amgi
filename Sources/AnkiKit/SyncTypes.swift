//
//  SyncTypes.swift
//  AnkiKit
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import Foundation

public enum SyncDirection: Sendable {
    case upload
    case download
}

public struct SyncError: Error, LocalizedError, Sendable, Equatable {
    public let message: String
    /// When set, an in-progress merge failed and the local-collection backup
    /// .apkg has been left on disk at this path so the user can recover.
    public let recoveryBackupPath: String?

    public init(message: String, recoveryBackupPath: String? = nil) {
        self.message = message
        self.recoveryBackupPath = recoveryBackupPath
    }

    public var errorDescription: String? { message }

    public static let authFailed = SyncError(message: "The username or password is wrong.")
    public static let fullSyncRequired = SyncError(message: "Full sync required")
    public static let fullUploadRequired = SyncError(message: "Full upload required")
}

/// How far a running collection sync is.
public enum SyncProgress: Sendable, Equatable {
    /// Bytes of a full upload or download.
    case transfer(done: Int64, total: Int64)
    /// What a normal sync has exchanged so far, in the engine's own words.
    case changes(String)
}

public struct MediaSyncProgress: Sendable, Equatable {
    public let checked: String
    public let added: String
    public let removed: String
    /// From 0 to 1, where the total is known.
    public let fraction: Double?

    public init(checked: String, added: String, removed: String, fraction: Double? = nil) {
        self.checked = checked
        self.added = added
        self.removed = removed
        self.fraction = fraction
    }
}

public struct MediaSyncStatus: Sendable, Equatable {
    public let active: Bool
    public let progress: MediaSyncProgress?

    public init(active: Bool, progress: MediaSyncProgress?) {
        self.active = active
        self.progress = progress
    }
}

/// Backend sync credentials. `endpoint` may be rewritten by the
/// backend mid-sync (server redirect) — call sites must use the
/// auth returned in `SyncCollectionResult` for subsequent RPCs.
public struct SyncAuth: Sendable, Equatable {
    public let hkey: String
    public let endpoint: String

    public init(hkey: String, endpoint: String) {
        self.hkey = hkey
        self.endpoint = endpoint
    }
}

/// Mirror of `Anki_Sync_SyncCollectionResponse.ChangesRequired`.
public enum SyncRequiredAction: Sendable, Equatable {
    case noChanges
    case normalSync
    case fullSync
    /// Local collection has no cards — upload is not an option.
    case fullDownload
    /// Remote collection has no cards — download is not an option.
    case fullUpload
    /// An enum case the backend introduced that we don't understand yet.
    case unrecognized(Int)
}

/// Decoded `SyncCollectionResponse`. `newEndpoint` is non-nil only
/// when the backend issued a redirect; callers should rebuild their
/// `SyncAuth` with this value before issuing follow-up RPCs.
public struct SyncCollectionResult: Sendable, Equatable {
    public let required: SyncRequiredAction
    public let newEndpoint: String?
    public let serverMediaUsn: Int32
    public let serverMessage: String

    public init(required: SyncRequiredAction, newEndpoint: String?, serverMediaUsn: Int32, serverMessage: String) {
        self.required = required
        self.newEndpoint = newEndpoint
        self.serverMediaUsn = serverMediaUsn
        self.serverMessage = serverMessage
    }
}

