//
//  ScratchCollection.swift
//  AnkiClientsTests
//
//  Created by Vladimir Gusev on 25.10.2026.
//

import Foundation
import AnkiBackend
import AnkiKit
import AnkiProtoBridge
import Testing

func withScratchCollection<T>(
    _ label: String,
    _ body: (AnkiBackend, URL) async throws -> T
) async throws -> T {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(label)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let backend = try AnkiBackend()
    try backend.openCollection(in: dir)
    defer { try? backend.closeCollection() }

    return try await body(backend, dir)
}

func addNote(_ front: String, to backend: AnkiBackend) async throws {
    let basic = try #require(try await backend.invoke(.notetypeNames).first { $0.name == "Basic" })
    var note = try await backend.invoke(.newNote(notetypeId: basic.id))
    note.fields = [front, "Back"]
    try await backend.invoke(.addNote(template: note, deckId: DeckID(1)))
}
