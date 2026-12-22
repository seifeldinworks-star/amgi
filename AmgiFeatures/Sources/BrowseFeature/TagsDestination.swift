//
//  TagsDestination.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 15.08.2026.
//

import Foundation
import CasePaths

/// Single source of truth for every modal axis on the tags screen: the
/// new-tag sheet and the delete and rename alerts.
@CasePathable
enum TagsDestination {
    case addTag(String)
    case deleteTag(String)
    case renameTag(TagRename)
}

/// In-flight rename. `original` is the tag being renamed; `newName` is what
/// the alert's text field edits.
struct TagRename {
    let original: String
    var newName: String

    init(original: String) {
        self.original = original
        self.newName = original
    }
}
