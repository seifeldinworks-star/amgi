//
//  Notes+Proto.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 13.05.2026.
//

package import AnkiKit
package import AnkiProto

// MARK: - Proto → mirror

package extension NoteRecord {
    init(_ proto: Anki_Notes_Note) {
        self.init(
            id: NoteID(proto.id),
            guid: proto.guid,
            mid: NotetypeID(proto.notetypeID),
            mod: Int64(proto.mtimeSecs),
            usn: proto.usn,
            tags: proto.tags.joined(separator: " "),
            fields: proto.fields
        )
    }
}

extension NoteRecord: BridgeDecodable {
    package typealias Proto = Anki_Notes_Note
}

// MARK: - Mirror → proto

package extension Anki_Notes_Note {
    init(_ record: NoteRecord) {
        self.init()
        self.id = record.id.rawValue
        self.guid = record.guid
        self.notetypeID = record.mid.rawValue
        self.fields = record.fields
        self.tags = record.tags
            .split(separator: " ")
            .map(String.init)
    }
}
