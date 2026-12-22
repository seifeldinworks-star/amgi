//
//  ReaderLookupNoteTemplateTests.swift
//  AnkiClientsTests
//
//  Created by Vladimir Gusev on 05.05.2026.
//

import Reader
import AnkiClients
import AnkiKit
import Testing

@Suite("ReaderLookupNoteTemplate")
struct ReaderLookupNoteTemplateTests {

    @Test("definitionsByDictionary preserves order and merges duplicates")
    func definitionsByDictionaryPreservesOrder() {
        let glossaries = [
            DictionaryLookupGlossary(dictionary: "DictA", definitions: ["A1", "A2"]),
            DictionaryLookupGlossary(dictionary: "DictB", definitions: ["B1"]),
            DictionaryLookupGlossary(dictionary: "DictA", definitions: ["A3"]),
        ]
        #expect(
            ReaderLookupNotePayload.definitionsByDictionary(from: glossaries)
                == ["A1\nA2\nA3", "B1"]
        )
    }

    private let payload = ReaderLookupNotePayload(
        term: "単語",
        reading: "たんご",
        sentence: "a < b",
        definitions: ["first\nsense", "second"]
    )

    @Test("Parts go to their fields as HTML, and parts sharing a field follow each other")
    func partsGoToTheirFields() {
        let template = ReaderLookupNoteTemplate(
            deckID: 7,
            notetypeID: 8,
            fields: [
                .term: "Front", .reading: "Front", .sentence: "Example",
                .definition1: "Def1", .definition2: "Def2", .definition3: "Def3", .pitch: "Pitch",
            ]
        )
        #expect(template.makeDraft(payload: payload) == AddNoteDraft(
            deckID: 7,
            notetypeID: 8,
            fieldValues: [
                "Front": "単語<br>たんご", "Example": "a &lt; b", "Def1": "first<br>sense", "Def2": "second",
            ]
        ))
    }

    @Test("Without a choice the word goes in front and its meaning behind")
    func emptyTemplateFillsABasicNote() {
        let values = ReaderLookupNoteTemplate.empty.makeDraft(payload: payload).fieldValues
        #expect(values["Front"] == "単語")
        #expect(values["Back"] == "first<br>sense<br>second")
    }

    @Test("Another note type forgets the fields it does not have")
    func anotherNoteTypeForgetsFields() {
        var template = ReaderLookupNoteTemplate(fields: [.term: "Front", .sentence: "Gone"])
        template.keepFields(in: ["Front", "Back"])
        #expect(template.fields == [.term: "Front"])
    }

    @Test("Survives being stored")
    func encodeDecodeRoundTrip() {
        let original = ReaderLookupNoteTemplate(deckID: 1, notetypeID: 2, fields: [.term: "Front"])
        #expect(ReaderLookupNoteTemplate.decode(from: original.encodedString()) == original)
        #expect(ReaderLookupNoteTemplate.decode(from: "") == .empty)
    }
}
