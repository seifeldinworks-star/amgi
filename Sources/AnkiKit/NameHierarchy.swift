//
//  NameHierarchy.swift
//  AnkiKit
//

import Foundation

/// Tag or deck names as the levels their "::" describes. A level that no name
/// stands for by itself is there too: "a::b" alone still gives "a".
public struct NameHierarchy: Equatable, Sendable {
    public let all: [String]
    private let childrenByParent: [String: [String]]

    public init(_ names: [String]) {
        var children: [String: [String]] = [:]
        var seen: Set<String> = []
        for name in names {
            var parent = ""
            for part in name.components(separatedBy: DeckName.separator) {
                let full = parent.isEmpty ? part : parent + DeckName.separator + part
                if seen.insert(full).inserted { children[parent, default: []].append(full) }
                parent = full
            }
        }
        all = names
        childrenByParent = children.mapValues { $0.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    }

    /// The names one level below `parent`; nil is the top.
    public func children(of parent: String?) -> [String] { childrenByParent[parent ?? ""] ?? [] }

    public func hasChildren(_ name: String) -> Bool { childrenByParent[name] != nil }

    public static func parent(of name: String) -> String? {
        name.range(of: DeckName.separator, options: .backwards).map { String(name[..<$0.lowerBound]) }
    }
}
