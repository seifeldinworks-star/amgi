//
//  CardRenderingClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CardRenderingClient: Sendable {
    public var renderCard: @Sendable (_ cardId: CardID) async throws -> RenderedCard
    public var getEmptyCardsReport: @Sendable () async throws -> EmptyCardsReport

    /// Renders a card template that has not yet been saved (uncommitted),
    /// using the provided notetype, template index, and sample field values.
    /// Returns a `RenderedCard` with front and back HTML; CSS is in `cardCSS`.
    public var renderUncommittedCard: @Sendable (
        _ notetype: Notetype,
        _ cardOrdinal: Int,
        _ sampleFields: [String]
    ) async throws -> RenderedCard

    /// Compares the expected answer text against the user-provided typed answer
    /// and returns colored diff HTML (correct chars green, incorrect red).
    /// `combining` controls Unicode combining-character handling.
    public var compareAnswer: @Sendable (
        _ expected: String,
        _ provided: String,
        _ combining: Bool
    ) async throws -> String

    /// Extracts the expected text for a cloze typed-answer at the given ordinal.
    public var extractClozeForTyping: @Sendable (
        _ text: String,
        _ ordinal: UInt32
    ) async throws -> String
}

extension CardRenderingClient: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            renderCard: { cardId in
                try await backend.invoke(.renderExistingCard(cardId: cardId))
            },
            getEmptyCardsReport: {
                try await backend.invoke(.getEmptyCardsReport)
            },
            renderUncommittedCard: { notetype, cardOrdinal, sampleFields in
                guard notetype.templates.indices.contains(cardOrdinal) else {
                    return RenderedCard(frontHTML: "", backHTML: "", cardCSS: "")
                }
                let template = notetype.templates[cardOrdinal]
                return try await backend.invoke(.renderUncommittedCard(
                    notetypeId: notetype.id,
                    template: template,
                    cardOrd: UInt32(clamping: template.ord ?? 0),
                    sampleFields: sampleFields
                ))
            },
            compareAnswer: { expected, provided, combining in
                try await backend.invoke(.compareAnswer(expected: expected, provided: provided, combining: combining))
            },
            extractClozeForTyping: { text, ordinal in
                try await backend.invoke(.extractClozeForTyping(text: text, ordinal: ordinal))
            }
        )
    }()
}

extension CardRenderingClient: TestDependencyKey {
    public static let testValue = CardRenderingClient()
}

extension DependencyValues {
    public var cardRenderingClient: CardRenderingClient {
        get { self[CardRenderingClient.self] }
        set { self[CardRenderingClient.self] = newValue }
    }
}
