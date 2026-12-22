//
//  ReviewDestination.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 18.08.2026.
//

import Foundation
import CasePaths
import AnkiKit
import ReviewCore

/// Single source of truth for every modal axis on the review screen: the note
/// editor, the template editor, the dictionary lookup popup and a picture.
///
/// Replaces three independent optionals (`editingNote`, `editingTemplate`,
/// `lookupQuery`) threaded down as three bindings, which between them could
/// encode states the screen has no rendering for — two editors asking to show
/// at once, or a lookup raised behind one.
///
/// The toolbar's "Look Up" opens the popup with no word yet: `.lookup("")`.
@CasePathable
enum ReviewDestination {
    case editNote(NoteRecord)
    case editTemplate(ReviewSession.TemplateTarget)
    case lookup(String, sentence: String? = nil)
    /// A picture of the card, full screen.
    case image(URL)
}
