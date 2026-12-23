//
//  CollectionClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros
public import Foundation

@DependencyClient
public struct CollectionClient: Sendable {
    public var close: @Sendable () async throws -> Void
    public var checkDatabase: @Sendable () async throws -> [String]
    /// Undoes the last collection operation and returns the engine's name for it.
    public var undoLast: @Sendable () async throws -> String
    /// Saves the cards, without media, as a .colpkg in `folder` and removes
    /// older ones beyond the limits. Returns false when nothing changed.
    public var createBackup: @Sendable (_ folder: URL) async throws -> Bool
    public var backupLimits: @Sendable () async throws -> BackupLimits
    public var setBackupLimits: @Sendable (_ limits: BackupLimits) async throws -> Void
}

extension CollectionClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            close: {
                try await backendOffload { try backend.closeCollection() }
            },
            checkDatabase: {
                try await backend.invoke(.checkDatabase)
            },
            undoLast: {
                try await backend.invoke(.undoLastAction)
            },
            createBackup: { folder in
                try await backendOffload {
                    guard try backend.invoke(.createBackup(folder: folder.path)) else { return false }
                    try backend.invoke(.awaitBackupCompletion)
                    return true
                }
            },
            backupLimits: {
                try await backend.invoke(.backupLimits)
            },
            setBackupLimits: { limits in
                try await backend.invoke(.setBackupLimits(limits))
            }
        )
    }()
}

extension CollectionClient: TestDependencyKey {
    public static let testValue = CollectionClient()
}

extension DependencyValues {
    public var collectionClient: CollectionClient {
        get { self[CollectionClient.self] }
        set { self[CollectionClient.self] = newValue }
    }
}
