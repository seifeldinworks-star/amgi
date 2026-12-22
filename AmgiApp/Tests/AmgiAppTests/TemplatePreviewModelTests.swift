//
//  TemplatePreviewModelTests.swift
//  AmgiAppTests
//

import AnkiClients
import AnkiKit
import AnkiServices
import ConcurrencyExtras
import Dependencies
import Testing
@testable import TemplatesFeature

@MainActor
struct TemplatePreviewModelTests {
    private struct Failure: Error {}

    private var notetype: Notetype {
        var notetype = Notetype()
        var template = Notetype.Template()
        template.name = "Forward"
        notetype.templates = [template]
        return notetype
    }

    private func state(
        templateIndex: Int = 0, render: @escaping @Sendable ([String]) throws -> RenderedCard
    ) async -> TemplatePreviewModel.State {
        await withDependencies {
            $0.noteClient.search = { _, _ in [] }
            $0.cardRenderingService.renderUncommittedCard = { _, _, fields in try render(fields) }
        } operation: {
            let model = TemplatePreviewModel(notetype: notetype, templateIndex: templateIndex, noteId: nil)
            #expect(model.state == .loading)
            await model.load()
            return model.state
        }
    }

    @Test func showsBothSides() async {
        let state = await state { _ in RenderedCard(frontHTML: "Q", backHTML: "A", cardCSS: "") }
        #expect(state == .loaded(front: "Q", back: "A"))
    }

    @Test func aCardWithoutTextIsEmpty() async {
        let state = await state { _ in RenderedCard(frontHTML: " \n", backHTML: "", cardCSS: "") }
        #expect(state == .empty)
    }

    @Test func aFailureOrAMissingTemplateSaysSo() async {
        guard case .failed = await state(render: { _ in throw Failure() }) else {
            Issue.record("a failed render was not reported"); return
        }
        guard case .failed = await state(
            templateIndex: 3, render: { _ in RenderedCard(frontHTML: "Q", backHTML: "", cardCSS: "") }
        ) else {
            Issue.record("a missing template was not reported"); return
        }
    }
}
