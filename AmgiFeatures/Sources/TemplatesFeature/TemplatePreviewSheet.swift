//
//  TemplatePreviewSheet.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import UI
import AnkiKit

/// The card as the unsaved templates would show it.
struct TemplatePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.cardPreview) private var cardPreview

    @State private var model: TemplatePreviewModel
    @State private var previewSide: CardPreviewSide = .front

    init(notetype: Notetype, templateIndex: Int, noteId: NoteID?) {
        _model = State(initialValue: TemplatePreviewModel(
            notetype: notetype, templateIndex: templateIndex, noteId: noteId
        ))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TemplatePreviewHeader(currentTemplateName: model.templateName, previewSide: $previewSide)
                content
            }
            .background(palette.surfaceElevated)
            .navigationTitle(L("Rendered preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
            .task { await model.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            placeholder(systemImage: "exclamationmark.triangle", text: message, tint: palette.warning)
        case .empty:
            placeholder(
                systemImage: "rectangle.slash", text: L("This card has no content to preview."),
                tint: palette.textTertiary
            )
        case .loaded(let front, let back):
            // The unsaved CSS from the editor, not the engine's copy.
            cardPreview?.card(
                html: previewSide == .front ? front : back,
                css: model.notetype.config.css,
                ordinal: model.templateIndex,
                isAnswerSide: previewSide == .back
            )
        }
    }

    private func placeholder(systemImage: String, text: String, tint: Color) -> some View {
        VStack(spacing: AmgiSpacing.sm) {
            Image(systemName: systemImage)
                .amgiFont(.sectionHeading)
                .foregroundStyle(tint)
            Text(text)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

enum CardPreviewSide: CaseIterable {
    case front
    case back

    var label: String {
        switch self {
        case .front: return L("Front")
        case .back: return L("Back")
        }
    }
}

struct TemplatePreviewHeader: View {
    let currentTemplateName: String
    @Binding var previewSide: CardPreviewSide

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(currentTemplateName)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textSecondary)

            Picker(L("Side"), selection: $previewSide) {
                ForEach(CardPreviewSide.allCases, id: \.self) { side in
                    Text(side.label).tag(side)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
        }
        .padding()
    }
}
