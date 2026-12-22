//
//  CollectionService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CollectionService: Sendable {
    public var checkDatabase: @Sendable () throws -> [String]
    /// Undoes the last collection operation and returns the engine's name for it.
    public var undoLast: @Sendable () throws -> String
}

extension CollectionService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            checkDatabase: {
                try backend.invoke(.checkDatabase)
            },
            undoLast: {
                try backend.invoke(.undoLastAction)
            }
        )
    }()
}

extension CollectionService: TestDependencyKey {
    public static let testValue = CollectionService()
}

extension DependencyValues {
    public var collectionService: CollectionService {
        get { self[CollectionService.self] }
        set { self[CollectionService.self] = newValue }
    }
}
