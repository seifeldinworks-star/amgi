//
//  SyncClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import AnkiKit
public import AnkiSync
public import Dependencies
import DependenciesMacros
public import Foundation

@DependencyClient
public struct SyncClient: Sendable {
    public var account: @Sendable () -> SyncAccount = { SyncAccount() }
    /// Leaves the Mac, or signs out of the server. The server's address stays
    /// for the next sign-in unless `forgettingServer`.
    public var signOut: @Sendable (_ forgettingServer: Bool) -> Void
    public var sync: @Sendable () async throws -> Void
    /// Replaces one side with the other. A download first keeps the cards here
    /// in `safetyFolder` as a .colpkg without media, and does not start when
    /// that fails. Nil is for the watch, which has no screen to restore from.
    public var fullSync: @Sendable (_ direction: SyncDirection, _ safetyFolder: URL?) async throws -> Void
    public var progress: @Sendable () throws -> SyncProgress?
    public var mediaSyncStatus: @Sendable () async throws -> MediaSyncStatus
    public var abortMediaSync: @Sendable () async throws -> Void
    public var abortSync: @Sendable () async throws -> Void

    /// Merge local + server collections by:
    /// 1. exporting local as a temporary .apkg
    /// 2. full-downloading the server's collection (replacing local on disk)
    /// 3. adding the local reviews, then importing the .apkg into the
    ///    just-downloaded collection
    /// 4. full-uploading the merged result back to the server
    /// 5. deleting the temporary .apkg on success
    ///
    /// Calls `progress` as each step starts. On partial failure, the temporary
    /// .apkg is left on disk and `SyncError.mergeFailed` carries its path.
    public var merge: @Sendable (_ progress: @escaping @Sendable (MergeStep) -> Void) async throws -> Void
}

extension SyncClient: TestDependencyKey {
    public static let testValue = SyncClient()
}

extension DependencyValues {
    public var syncClient: SyncClient {
        get { self[SyncClient.self] }
        set { self[SyncClient.self] = newValue }
    }
}
