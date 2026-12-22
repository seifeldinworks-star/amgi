//
//  CollectionClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CollectionClient: Sendable {
    public var close: @Sendable () async throws -> Void
    public var checkDatabase: @Sendable () async throws -> [String]
    /// Undoes the last collection operation and returns the engine's name for it.
    public var undoLast: @Sendable () async throws -> String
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
