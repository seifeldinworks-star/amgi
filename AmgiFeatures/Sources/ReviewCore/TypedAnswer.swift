//
//  TypedAnswer.swift
//  ReviewCore
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import OSLog
import SwiftUI
import AppCore
#if canImport(UIKit)
import UIKit
#endif
import AmgiCardWeb
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
// MARK: - Typed-answer state resolution

/// What the card asks the user to type, or nil when it asks for nothing.
func typedAnswerState(
    frontHTML: String,
    note: NoteRecord,
    notetype: Notetype,
    cardOrdinal: UInt32,
    cardRendering: CardRenderingClient
) async -> TypedAnswerState? {
    guard let placeholder = firstTypedAnswerPlaceholder(in: frontHTML, cardOrdinal: cardOrdinal) else { return nil }
    let index = notetype.fields.firstIndex { $0.name == placeholder.fieldName }
    var expected = ""
    if let index {
        guard note.fields.indices.contains(index) else { return nil }
        expected = note.fields[index]
        if let clozeOrdinal = placeholder.clozeOrdinal {
            do {
                expected = try await cardRendering.extractClozeForTyping(expected, clozeOrdinal)
            } catch {
                Log.review.error("Reading the typed cloze failed: \(error)")
                return nil
            }
        }
    }
    let config = index.map { notetype.fields[$0].config } ?? Notetype.Field.Config()
    return TypedAnswerState(
        placeholder: placeholder.rawToken,
        expected: expected,
        combining: placeholder.combining,
        fontName: config.fontName.isEmpty ? "-apple-system" : config.fontName,
        fontSize: config.fontSize == 0 ? 18 : config.fontSize
    )
}

/// Substitutes the `[[type:…]]` placeholder in a rendered back side with the
/// engine's answer diff. Off the main thread, which has the answer to show.
@concurrent
func typedAnswerBackHTML(
    state: TypedAnswerState,
    typedAnswer: String,
    renderedBackHTML: String,
    cardRendering: CardRenderingClient
) async -> String {
    guard renderedBackHTML.contains(state.placeholder) else {
        return renderedBackHTML
    }
    if state.expected.isEmpty {
        return renderedBackHTML.replacingOccurrences(of: state.placeholder, with: "")
    }
    do {
        let diff = try await cardRendering.compareAnswer(state.expected, typedAnswer, state.combining)
        let wrapped = "<div style=\"font-family: '\(state.fontName)'; font-size: \(state.fontSize)px\">\(diff)</div>"
        return renderedBackHTML.replacingOccurrences(of: state.placeholder, with: wrapped)
    } catch {
        Log.review.error("compareAnswer failed: \(error)")
        return renderedBackHTML.replacingOccurrences(of: state.placeholder, with: "")
    }
}

// MARK: - Placeholder parsing

private struct TypedAnswerPlaceholder {
    let rawToken: String
    let fieldName: String
    let combining: Bool
    let clozeOrdinal: UInt32?
}

private func firstTypedAnswerPlaceholder(in html: String, cardOrdinal: UInt32) -> TypedAnswerPlaceholder? {
    guard let regex = try? NSRegularExpression(pattern: #"\[\[type:(.+?)\]\]"#) else {
        return nil
    }
    let nsRange = NSRange(html.startIndex..., in: html)
    guard let match = regex.firstMatch(in: html, range: nsRange),
          let rawRange = Range(match.range(at: 0), in: html),
          let specRange = Range(match.range(at: 1), in: html)
    else {
        return nil
    }

    var spec = String(html[specRange])
    var combining = true
    var clozeOrdinal: UInt32?

    if spec.hasPrefix("cloze:") {
        spec.removeFirst("cloze:".count)
        clozeOrdinal = cardOrdinal + 1
    }
    if spec.hasPrefix("nc:") {
        spec.removeFirst("nc:".count)
        combining = false
    }

    guard !spec.isEmpty else { return nil }

    return TypedAnswerPlaceholder(
        rawToken: String(html[rawRange]),
        fieldName: spec,
        combining: combining,
        clozeOrdinal: clozeOrdinal
    )
}

func strippingTypedAnswerPlaceholders(from html: String) -> String {
    replacingTypedAnswerPlaceholders(in: html, with: "")
}

/// Puts `replacement` where the answer is typed or compared.
package func replacingTypedAnswerPlaceholders(in html: String, with replacement: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: #"\[\[type:.+?\]\]"#) else {
        return html
    }
    let range = NSRange(html.startIndex..., in: html)
    return regex.stringByReplacingMatches(in: html, range: range, withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
}
