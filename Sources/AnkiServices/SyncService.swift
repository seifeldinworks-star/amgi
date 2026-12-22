//
//  SyncService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AnkiBackend
import AnkiProtoBridge
import AnkiSync
public import AnkiKit
public import Dependencies
import DependenciesMacros
import Foundation
import Logging

private let logger = Logger(label: "com.ankiapp.sync.service")

@DependencyClient
public struct SyncService: Sendable {
    public var sync: @Sendable (_ endpoint: String, _ hostKey: String) async throws -> Void
    public var fullSync: @Sendable (_ endpoint: String, _ hostKey: String, _ direction: SyncDirection, _ syncMedia: Bool) async throws -> Void
    /// How far the running collection sync is, or nil when nothing is running.
    public var progress: @Sendable () throws -> SyncProgress?
    public var mediaSyncStatus: @Sendable () async throws -> MediaSyncStatus
    public var abortMediaSync: @Sendable () async throws -> Void
    public var abortSync: @Sendable () async throws -> Void
    public var login: @Sendable (_ endpoint: String, _ username: String, _ password: String) async throws -> String
}

extension SyncService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            sync: { endpoint, hostKey in
                var auth = SyncAuth(hkey: hostKey, endpoint: try SyncEndpoint.normalized(endpoint))

                do {
                    try Task.checkCancellation()
                    let result = try await backend.invoke(.syncCollection(auth: auth, syncMedia: true))
                    try Task.checkCancellation()
                    logger.info("SyncCollection: required=\(result.required), message='\(result.serverMessage)'")

                    if let rawEndpoint = result.newEndpoint {
                        let newEndpoint = try SyncEndpoint.normalized(rawEndpoint)
                        auth = SyncAuth(hkey: auth.hkey, endpoint: newEndpoint)
                        try KeychainHelper.saveCurrentEndpoint(newEndpoint)
                    }

                    switch result.required {
                    case .noChanges, .normalSync:
                        return

                    case .fullSync:
                        logger.info("Full sync required - user must choose direction")
                        throw SyncError.fullSyncRequired

                    case .fullDownload:
                        logger.info("Full download required (local collection empty)")
                        try Task.checkCancellation()
                        try await backend.invoke(.fullUploadOrDownload(
                            auth: auth, upload: false, serverUsn: result.serverMediaUsn
                        ))
                        let problems = try await backendOffload { try backend.invoke(.checkDatabase) }
                        if !problems.isEmpty {
                            logger.notice("checkDatabase found problems after full download: \(problems)")
                        }

                    case .fullUpload:
                        logger.info("Full upload required - user must confirm")
                        throw SyncError.fullUploadRequired

                    case .unrecognized(let v):
                        // Reporting success here would tell the user their
                        // work is safe when nothing was transferred.
                        logger.error("Unrecognized sync state: \(v)")
                        throw SyncError(message: "The server reported an unrecognized sync state (\(v)). Nothing was transferred.")
                    }
                } catch let error as BackendError {
                    logger.error("Sync error: \(error.message)")
                    throw syncError(from: error, endpoint: auth.endpoint)
                }
            },
            fullSync: { endpoint, hostKey, direction, syncMedia in
                let auth = SyncAuth(hkey: hostKey, endpoint: try SyncEndpoint.normalized(endpoint))
                do {
                    try await backend.invoke(.fullUploadOrDownload(
                        auth: auth, upload: direction == .upload, serverUsn: nil
                    ))
                    // serverUsn 0 would claim a known media version; SyncMedia fetches the real one.
                    try Task.checkCancellation()
                    if syncMedia { try await backend.invoke(.syncMedia(auth: auth)) }
                } catch let error as BackendError {
                    throw syncError(from: error, endpoint: auth.endpoint)
                }
            },
            progress: { try backend.invoke(.syncProgress) },
            mediaSyncStatus: {
                do {
                    return try await backend.invoke(.mediaSyncStatus)
                } catch let error as BackendError {
                    throw SyncError(message: error.message)
                }
            },
            abortMediaSync: {
                do {
                    try await backend.invoke(.abortMediaSync)
                } catch let error as BackendError {
                    throw SyncError(message: error.message)
                }
            },
            abortSync: {
                do {
                    try await backend.invoke(.abortSync)
                } catch let error as BackendError {
                    throw SyncError(message: error.message)
                }
            },
            login: { endpoint, username, password in
                let endpoint = try SyncEndpoint.normalized(endpoint)
                do {
                    return try await backend.invoke(.syncLogin(
                        endpoint: endpoint, username: username, password: password
                    ))
                } catch let error as BackendError {
                    logger.error("Login failed: \(error.message)")
                    throw syncError(from: error, endpoint: endpoint)
                }
            }
        )
    }()
}

/// Tells a wrong password from a server that cannot be reached. A server at home
/// is mostly unreachable for reasons the user can fix, so those are named.
func syncError(from error: BackendError, endpoint: String) -> SyncError {
    if error.isSyncAuthError { return .authFailed }
    guard error.kind == .networkError, SyncEndpoint.isPrivate(endpoint) else {
        return SyncError(message: error.message)
    }
    return SyncError(message: """
        Can't reach \(endpoint). Check that the computer is on and on the same network, \
        and that Amgi is allowed in Settings > Privacy & Security > Local Network.
        """)
}

extension SyncService: TestDependencyKey {
    public static let testValue = SyncService()
}

extension DependencyValues {
    public var syncService: SyncService {
        get { self[SyncService.self] }
        set { self[SyncService.self] = newValue }
    }
}
