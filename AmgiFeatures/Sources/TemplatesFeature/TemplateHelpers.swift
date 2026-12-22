//
//  TemplateHelpers.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import Foundation
import AnkiKit

// MARK: - Sort / filter helpers

func sortDeckTemplateEntries(
    _ entries: [NotetypeNameId]
) -> [NotetypeNameId] {
    entries.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
}

func filterDeckTemplateEntries(
    _ entries: [NotetypeNameId],
    searchText: String
) -> [NotetypeNameId] {
    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return entries }
    return entries.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
}

// MARK: - Card preview helpers

/// Splits a `NoteRecord.flds` blob (FF-separated by Anki convention) into
/// the per-field strings consumed by the uncommitted-card renderer.
func buildSampleFields(from note: NoteRecord) -> [String] {
    note.flds
        .split(separator: "\u{1f}", omittingEmptySubsequences: false)
        .map(String.init)
}

/// Empty-fields placeholder for previewing an unsaved template before any
/// real note exists.
func makeEmptySampleFields(fieldCount: Int) -> [String] {
    Array(repeating: "", count: max(fieldCount, 0))
}
