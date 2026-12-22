//
//  ScratchCollection.swift
//  AnkiServicesTests
//
//  Created by Vladimir Gusev on 25.10.2026.
//

import Foundation
import AnkiBackend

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
