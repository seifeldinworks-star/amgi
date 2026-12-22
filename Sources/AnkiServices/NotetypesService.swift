//
//  NotetypesService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct NotetypesService: Sendable {
    public var getNotetypeNames: @Sendable () throws -> [(id: NotetypeID, name: String)]
    public var getNotetype: @Sendable (_ id: NotetypeID) throws -> NotetypeInfo
}

extension NotetypesService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            getNotetypeNames: {
                try backend.invoke(.notetypeNames).map { (id: $0.id, name: $0.name) }
            },
            getNotetype: { id in
                let notetype = try backend.invoke(.notetype(for: id))
                return NotetypeInfo(
                    id: notetype.id,
                    name: notetype.name,
                    fieldNames: notetype.fields.map(\.name)
                )
            }
        )
    }()
}

extension NotetypesService: TestDependencyKey {
    public static let testValue = NotetypesService()
}

extension DependencyValues {
    public var notetypesService: NotetypesService {
        get { self[NotetypesService.self] }
        set { self[NotetypesService.self] = newValue }
    }
}
