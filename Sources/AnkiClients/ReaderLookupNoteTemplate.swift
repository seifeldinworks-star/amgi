//
//  ReaderLookupNoteTemplate.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 05.05.2026.
//

public import Reader
public import AnkiKit
import Foundation

/// Lookup-derived data the user wants to fold into a new Anki note.
/// Pure value type — the popup builds one of these from a
/// `DictionaryLookupEntry` and its sentence, then a template
/// projects it onto the user's chosen notetype field names.
public struct ReaderLookupNotePayload: Sendable, Hashable {
    public var term: String
    public var reading: String?
    public var sentence: String?
    public var definitions: [String]
    public var dictionaries: String?
    public var frequency: String?
    public var pitch: String?
    public var deinflection: String?
    public var matched: String?
    public var source: String?
    public var rules: String?

    public init(
        term: String,
        reading: String? = nil,
        sentence: String? = nil,
        definitions: [String] = [],
        dictionaries: String? = nil,
        frequency: String? = nil,
        pitch: String? = nil,
        deinflection: String? = nil,
        matched: String? = nil,
        source: String? = nil,
        rules: String? = nil
    ) {
        self.term = term
        self.reading = reading
        self.sentence = sentence
        self.definitions = definitions
        self.dictionaries = dictionaries
        self.frequency = frequency
        self.pitch = pitch
        self.deinflection = deinflection
        self.matched = matched
        self.source = source
        self.rules = rules
    }

    public var normalizedDefinitions: [String] {
        definitions
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Collapses a lookup's per-dictionary glossary list into one
    /// definition-string per dictionary. Preserves dictionary order
    /// (deduped) and joins multi-sense definitions inside each
    /// dictionary with newlines — matches DreamAfar's output shape so
    /// the same field-mapping templates work across forks.
    public static func definitionsByDictionary(from glossaries: [DictionaryLookupGlossary]) -> [String] {
        var orderedDictionaries: [String] = []
        var grouped: [String: [String]] = [:]

        for glossary in glossaries {
            let key = glossary.dictionary.trimmingCharacters(in: .whitespacesAndNewlines)
            let definitions = glossary.definitions
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !definitions.isEmpty else { continue }
            if grouped[key] == nil {
                orderedDictionaries.append(key)
                grouped[key] = []
            }
            grouped[key, default: []].append(contentsOf: definitions)
        }

        return orderedDictionaries.compactMap { key in
            let merged = grouped[key, default: []]
            return merged.isEmpty ? nil : merged.joined(separator: "\n")
        }
    }
}

/// Where each part of a lookup goes in a new note. Stored as JSON in the
/// dictionary settings.
public struct ReaderLookupNoteTemplate: Codable, Hashable, Sendable {
    public enum Part: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
        case term, reading, sentence
        case definitions, definition1, definition2, definition3
        case dictionaries, frequency, pitch, deinflection, matched, source, rules
    }

    public var deckID: Int64?
    public var notetypeID: Int64?
    /// The note field of each part. A part without one is left out.
    public var fields: [Part: String]

    public static let empty = Self()

    public init(deckID: Int64? = nil, notetypeID: Int64? = nil, fields: [Part: String] = [:]) {
        self.deckID = deckID
        self.notetypeID = notetypeID
        self.fields = fields
    }

    public func encodedString() -> String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    public static func decode(from string: String) -> Self {
        (try? JSONDecoder().decode(Self.self, from: Data(string.utf8))) ?? .empty
    }

    /// Forgets the fields another note type does not have.
    public mutating func keepFields(in names: [String]) {
        fields = fields.filter { names.contains($0.value) }
    }

    public func makeDraft(payload: ReaderLookupNotePayload) -> AddNoteDraft {
        var values: [String: String] = [:]
        if fields.isEmpty {
            // Nothing chosen yet: the word in front and its meaning behind,
            // under the field names the usual note types have.
            for name in ["Front", "Text", "Expression", "Word"] { values[name] = Self.html(payload.term) }
            for name in ["Back", "Extra", "Meaning", "Definition"] { values[name] = payload.html(for: .definitions) }
            values["Reading"] = payload.html(for: .reading)
            values["Sentence"] = payload.html(for: .sentence)
        } else {
            for part in Part.allCases {
                guard let name = fields[part], let html = payload.html(for: part) else { continue }
                values[name] = values[name].map { $0 + "<br>" + html } ?? html
            }
        }
        return AddNoteDraft(deckID: deckID, notetypeID: notetypeID, fieldValues: values)
    }

    /// Note fields hold HTML, and a lookup is plain text.
    fileprivate static func html(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\n", with: "<br>")
    }
}

private extension ReaderLookupNotePayload {
    func html(for part: ReaderLookupNoteTemplate.Part) -> String? {
        let definitions = normalizedDefinitions
        func definition(_ index: Int) -> String? {
            definitions.indices.contains(index) ? definitions[index] : nil
        }
        let text = switch part {
        case .term: term
        case .reading: reading
        case .sentence: sentence
        case .definitions: definitions.joined(separator: "\n")
        case .definition1: definition(0)
        case .definition2: definition(1)
        case .definition3: definition(2)
        case .dictionaries: dictionaries
        case .frequency: frequency
        case .pitch: pitch
        case .deinflection: deinflection
        case .matched: matched
        case .source: source
        case .rules: rules
        }
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return ReaderLookupNoteTemplate.html(text)
    }
}
