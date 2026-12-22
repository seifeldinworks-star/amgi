//
//  CollectionOpsRequests.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 13.05.2026.
//

import Foundation
public import AnkiBackend
import AnkiKit
import AnkiProto
import SwiftProtobuf

// MARK: - checkDatabase

extension Request where Response == [String] {
    public static var checkDatabase: Self {
        .empty(
            serviceId: ServiceID.collection,
            methodId: CollectionOpsMethod.checkDatabase,
            changesCards: true,
            decode: { bytes in
                try Anki_Collection_CheckDatabaseResponse(serializedBytes: bytes).problems
            }
        )
    }
}

// MARK: - undo / hasUndoableAction

extension Request where Response == String {
    /// Undoes the last user-visible operation and returns its name, such as
    /// "Answer Card". The backend returns an `undoEmpty` error if the undo
    /// stack is empty, which the service-level code is free to swallow.
    public static var undoLastAction: Self {
        .empty(
            serviceId: ServiceID.collection,
            methodId: CollectionOpsMethod.undo,
            changesCards: true,
            decode: { try Anki_Collection_OpChangesAfterUndo(serializedBytes: $0).operation }
        )
    }
}

extension Request where Response == Bool {
    /// Returns true when the next call to `.undoLastAction` would have
    /// something to undo. Surfaces `!UndoStatus.undo.isEmpty`.
    public static var hasUndoableAction: Self {
        .empty(
            serviceId: ServiceID.collection,
            methodId: CollectionOpsMethod.getUndoStatus,
            decode: { bytes in
                let proto = try Anki_Collection_UndoStatus(serializedBytes: bytes)
                return !proto.undo.isEmpty
            }
        )
    }
}

// MARK: - progress / abort

extension Request where Response == String? {
    /// What a running import or export is doing, in the engine's own words.
    /// Skips the backend lock, which the running operation holds.
    public static var packageProgress: Self {
        var request = Self.empty(
            serviceId: ServiceID.collection,
            methodId: CollectionOpsMethod.latestProgress,
            decode: { bytes in
                switch try Anki_Collection_Progress(serializedBytes: bytes).value {
                case .importing(let text), .exporting(let text): text
                default: nil
                }
            }
        )
        request.bypassesLock = true
        return request
    }
}

extension Request where Response == Void {
    /// Asks the running operation to stop. It ends with an `interrupted` error.
    public static var requestAbort: Self {
        var request = Self.empty(
            serviceId: ServiceID.collection,
            methodId: CollectionOpsMethod.setWantsAbort,
            decode: { _ in () }
        )
        request.bypassesLock = true
        return request
    }
}
