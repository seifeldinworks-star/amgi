//
//  TemplateCardPreview.swift
//  ReviewFeature
//

package import SwiftUI
import ReviewCore
import TemplatesFeature
import Theme

private struct TemplateCardPreview: CardPreviewProviding {
    /// Nothing is typed in a preview, so a box shows where the answer goes.
    private static let answerBox = """
        <div style="border:1px solid currentColor;border-radius:6px;padding:6px;opacity:.5">\(L("Type the answer"))</div>
        """

    func card(html: String, css: String, ordinal: Int, isAnswerSide: Bool) -> AnyView {
        AnyView(CardWebView(
            html: replacingTypedAnswerPlaceholders(in: html, with: Self.answerBox),
            cardCSS: css,
            autoplayEnabled: false,
            isAnswerSide: isAnswerSide,
            cardOrdinal: UInt32(clamping: ordinal)
        ))
    }
}

package extension View {
    /// Lets the template editor below this view draw real cards.
    func templateCardPreview() -> some View {
        environment(\.cardPreview, TemplateCardPreview())
    }
}
