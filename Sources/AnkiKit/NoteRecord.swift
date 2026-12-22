//
//  NoteRecord.swift
//  AnkiKit
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public struct NoteRecord: Sendable, Hashable, Identifiable {
    public let id: NoteID
    public var guid: String
    public var mid: NotetypeID
    public var mod: Int64
    public var usn: Int32
    public var tags: String
    /// One value for each field of the note type, in its order.
    public var fields: [String]

    public init(
        id: NoteID, guid: String, mid: NotetypeID, mod: Int64,
        usn: Int32 = -1, tags: String = "", fields: [String]
    ) {
        self.id = id; self.guid = guid; self.mid = mid; self.mod = mod
        self.usn = usn; self.tags = tags; self.fields = fields
    }

    /// What lists show for the note.
    public var firstField: String { fields.first ?? "" }

    /// Image-occlusion notes carry an `image-occlusion:` marker in a field;
    /// they need the mask editor rather than the plain note editor.
    public var isImageOcclusionNote: Bool {
        fields.contains { $0.contains("image-occlusion:") }
    }
}
