//
//  DeckConfigDestination.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import AnkiKit
import CasePaths

@CasePathable
enum DeckConfigDestination {
    case alert(DeckConfigAlert)
    case prompt(DeckConfigPrompt)
    case route(DeckConfigRoute)
}

@CasePathable
enum DeckConfigAlert {
    case saveFailed(String)
    case fsrsError(title: String, message: String)
    case presetError(String)
    case deletePresetConfirm
    case discardChanges(before: DiscardingStep)
}

/// What the user was doing that would lose the unsaved changes.
enum DiscardingStep {
    case close
    case selectPreset(DeckConfig)
    case addPreset
}

enum DeckConfigPrompt: String, Identifiable {
    case createPreset
    case renamePreset

    var id: String { rawValue }
}

enum DeckConfigRoute: Hashable {
    case simulator(FsrsSimulatorContext)
}
