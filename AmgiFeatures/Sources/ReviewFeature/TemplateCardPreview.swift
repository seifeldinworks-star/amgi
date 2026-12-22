//
//  TemplateCardPreview.swift
//  ReviewFeature
//

package import SwiftUI
import TemplatesFeature

private struct TemplateCardPreview: CardPreviewProviding {
    func card(html: String, css: String, ordinal: Int, isAnswerSide: Bool) -> AnyView {
        AnyView(CardWebView(
            html: html,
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
