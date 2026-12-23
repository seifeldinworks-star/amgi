//
//  PastedSearch.swift
//  AnkiKit
//

import Foundation

/// A search that names its notes or cards one by one, as AMBOSS copies it with
/// "Copy Anki query".
public enum PastedSearch {
    /// The search to run. Nil when the text names no note and no card.
    public static func search(in text: String) -> String? {
        let term = /([nc]id):(\d+(?:,\d+)*)/
        let terms = text.matches(of: term)
        guard let key = terms.first?.output.1 else { return nil }
        let rest = text.replacing(term, with: " ").split { $0.isWhitespace || "()\",".contains($0) }
        guard terms.allSatisfy({ $0.output.1 == key }), rest.allSatisfy({ $0.lowercased() == "or" }) else { return text }
        // The engine takes a long list in one term, but not a thousand terms.
        return "\(key):" + terms.map { String($0.output.2) }.joined(separator: ",")
    }
}
