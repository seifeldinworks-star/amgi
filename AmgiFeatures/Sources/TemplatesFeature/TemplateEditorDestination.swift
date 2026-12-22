//
//  TemplateEditorDestination.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 18.08.2026.
//

import Foundation
import CasePaths

/// Single source of truth for every modal axis on the template editor: the
/// save-failure alert, the discard-changes dialog, and the render preview.
@CasePathable
enum TemplateEditorDestination {
    case saveError
    case discardChanges
    case preview
}
