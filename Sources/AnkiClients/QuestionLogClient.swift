//
//  QuestionLogClient.swift
//  AnkiClients
//

import AnkiBackend
public import AnkiKit
public import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
public struct QuestionLogClient: Sendable {
    public var load: @Sendable () async throws -> QuestionLog
    public var save: @Sendable (_ log: QuestionLog) async throws -> Void
}

extension QuestionLogClient: DependencyKey {
    public static let testValue = QuestionLogClient()

    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        let key = "amgiQuestionLog"
        return Self(
            load: {
                try await backendOffload {
                    guard let json = try backend.getConfigRawJSON(for: key) else { return QuestionLog() }
                    return try JSONDecoder().decode(QuestionLog.self, from: json)
                }
            },
            save: { log in
                try await backendOffload {
                    try backend.setConfigRawJSON(JSONEncoder().encode(log), for: key)
                }
            }
        )
    }()
}

extension DependencyValues {
    public var questionLogClient: QuestionLogClient {
        get { self[QuestionLogClient.self] }
        set { self[QuestionLogClient.self] = newValue }
    }
}
