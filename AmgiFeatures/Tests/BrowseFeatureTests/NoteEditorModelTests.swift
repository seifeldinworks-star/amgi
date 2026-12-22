//
//  NoteEditorModelTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import BrowseFeature

@Suite("Editing a note")
@MainActor
struct NoteEditorModelTests {
    private static let front = "<b>Aorta</b><ul><li>arch</li></ul><img src=\"heart.png\">"

    private func model(save: @escaping @Sendable (NoteRecord) async throws -> Void) async -> NoteEditorModel {
        let model = withDependencies {
            $0.noteClient.save = save
            $0.notetypesService.getNotetype = { _ in
                NotetypeInfo(id: NotetypeID(1), name: "Basic", fieldNames: ["Front", "Back"])
            }
        } operation: {
            NoteEditorModel(note: NoteRecord(
                id: NoteID(1), guid: "g", mid: NotetypeID(1), mod: 0, tags: " heart ",
                flds: "\(Self.front)\u{1f}back", sfld: "", csum: 0
            ))
        }
        await model.loadNote()
        return model
    }

    @Test("only a real change counts as unsaved, and a failed save says why")
    func unsavedChanges() async {
        let model = await model { _ in throw CocoaError(.fileWriteOutOfSpace) }
        #expect(!model.hasUnsavedChanges)
        model.tags = "heart vessels"
        #expect(model.hasUnsavedChanges)
        #expect(await model.save() == false)
        #expect(model.saveError != nil)
        #expect(model.hasUnsavedChanges)
    }

    @Test("the field editor shows the stored HTML and leaves it alone until it is edited")
    func fieldEditorKeepsFormatting() {
        var stored = Self.front
        let binding = Binding(get: { stored }, set: { stored = $0 })
        let coordinator = RichNoteFieldEditor.Coordinator(htmlText: binding)
        let view = UITextView()
        view.text = Self.front
        coordinator.attach(textView: view)

        coordinator.textViewDidBeginEditing(view)
        coordinator.textViewDidEndEditing(view)
        #expect(stored == Self.front)

        view.text = Self.front + "!"
        coordinator.textViewDidChange(view)
        #expect(stored == Self.front + "!")
    }

    @Test("Return and pasted text become line breaks the card shows")
    func lineBreaks() {
        typealias Editor = RichNoteFieldEditor.Coordinator
        #expect(Editor.lineBreaksAsHTML("\n", after: "<b>one</b>") == "<br>\n")
        #expect(Editor.lineBreaksAsHTML("a\r\nb\n\nc", after: "") == "a<br>\nb<br>\n<br>\nc")
        #expect(Editor.lineBreaksAsHTML("plain", after: "") == nil)
        #expect(Editor.lineBreaksAsHTML("<ul>\n<li>a</li>", after: "") == nil)
        #expect(Editor.lineBreaksAsHTML("\n", after: "<PRE>code") == nil)
        #expect(Editor.lineBreaksAsHTML("\n", after: "<pre>code</pre>") == "<br>\n")
        #expect(Editor.lineBreaksAsHTML("\n", after: "<img ") == nil)
        #expect(Editor.lineBreaksAsHTML("\n", after: "pH < 7.35") == "<br>\n")
        #expect(Editor.lineBreaksAsHTML("pH < 7.35\nHCO3 < 22", after: "") == "pH < 7.35<br>\nHCO3 < 22")
        #expect(Editor.lineBreaksAsHTML("\n", after: "<pre>a</pre> <pre>\nb") == nil)
    }

    @Test("changing the note type keeps what was typed")
    func carryOver() {
        #expect(AddNoteModel.carryOver(["q", "a"], from: ["Front", "Back"], to: ["Text", "Back"]) == ["q", "a"])
        #expect(AddNoteModel.carryOver(["q", "a"], from: ["Front", "Back"], to: ["Back", "Front", "Extra"]) == ["a", "q", ""])
        #expect(AddNoteModel.carryOver(["", "a"], from: ["Front", "Back"], to: ["Text"]) == ["a"])
    }
}
