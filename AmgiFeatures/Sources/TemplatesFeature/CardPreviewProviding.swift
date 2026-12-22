//
//  CardPreviewProviding.swift
//  TemplatesFeature
//

package import SwiftUI

/// Draws a card the way the review screen does.
///
/// `ReviewFeature` owns the card view and imports this module to open the
/// template editor, so the editor's preview receives the view from outside.
/// Conforming types must have no stored properties: SwiftUI then sees an
/// unchanged value on every pass (see `LookupPopupProviding`).
@MainActor
package protocol CardPreviewProviding {
    func card(html: String, css: String, ordinal: Int, isAnswerSide: Bool) -> AnyView
}

package extension EnvironmentValues {
    /// `nil` in a preview or a test host, where no card is drawn.
    @Entry var cardPreview: (any CardPreviewProviding)? = nil
}
