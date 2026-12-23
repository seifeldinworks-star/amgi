//
//  AnkiHub.swift
//  AnkiKit
//

public import Foundation

/// Decks that AnkiHub keeps up to date, such as AnKing. Its terms let nothing
/// but its own add-on and a browser talk to it, so Amgi only reads the mark the
/// add-on leaves on each note and opens web pages.
public enum AnkiHub {
    /// Finds every note that came from AnkiHub.
    public static let search = "ankihub_id:_*"

    private static let fieldName = "ankihub_id"

    /// Whether a field looks like the mark, before anyone asks for its name.
    public static func mayKnow(_ note: NoteRecord) -> Bool { note.fields.contains { id(in: $0) != nil } }

    /// Where the note can be looked up and changes to it suggested. Nil for a
    /// note of the user's own.
    public static func page(of note: NoteRecord, fieldNames: [String]) -> URL? {
        guard let place = fieldNames.firstIndex(of: fieldName), note.fields.indices.contains(place),
              let id = id(in: note.fields[place]) else { return nil }
        return URL(string: "https://app.ankihub.net/decks/notes/\(id.uuidString.lowercased())")
    }

    private static func id(in field: String) -> UUID? {
        UUID(uuidString: field.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
