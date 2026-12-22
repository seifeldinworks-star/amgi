//
//  DeckName.swift
//  AnkiKit
//

import Foundation

/// The parts of a deck's name. "::" separates a deck from the one it is in,
/// and tags are named the same way.
public enum DeckName {
    public static let separator = "::"

    /// The deck's own name, without the decks it is in.
    public static func last(_ name: String) -> String {
        name.components(separatedBy: separator).last { !$0.isEmpty } ?? name
    }

    /// The decks it is in, to show next to `last`. Nil at the top level.
    public static func parentPath(_ name: String) -> String? {
        let parents = name.components(separatedBy: separator).dropLast()
        return parents.isEmpty ? nil : parents.joined(separator: " › ")
    }
}

extension DeckInfo {
    public var isTopLevel: Bool { !name.contains(DeckName.separator) }
}
