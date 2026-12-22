//
//  NotetypeTypes.swift
//  AnkiKit
//
//  Created by Vladimir Gusev on 01.04.2026.
//

public struct NewNoteTemplate: Sendable {
    public let notetypeId: NotetypeID
    public var fields: [String]
    public var tags: [String]
    public let guid: String

    package init(notetypeId: NotetypeID, fields: [String], guid: String = "") {
        self.notetypeId = notetypeId
        self.fields = fields
        self.tags = []
        self.guid = guid
    }
}
