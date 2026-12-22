//
//  ImageOcclusionWorkspaceModel+Undo.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 20.08.2026.
//

#if canImport(UIKit)
import Theme
import SwiftUI
import UIKit

// MARK: - Undo

extension ImageOcclusionWorkspaceModel {
    func currentSnapshot() -> IOMaskSnapshot {
        IOMaskSnapshot(
            masks: masks,
            selectedMaskIndex: selectedMaskIndex,
            selectedMaskIndices: Set(activeSelectionIndices)
        )
    }

    func commitSnapshot(_ snapshot: IOMaskSnapshot) {
        let previous = currentSnapshot()
        applySnapshot(snapshot)
        registerUndo(previous: previous, current: snapshot)
    }

    func registerUndo(previous: IOMaskSnapshot, current: IOMaskSnapshot) {
        // The model is the undo target now that this is a class, so the
        // registered blocks die with it. UndoManager invokes them on the
        // thread that registered them, which is always the main actor here.
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.restoreSnapshot(previous, redo: current)
            }
        }
    }

    func restoreSnapshot(_ snapshot: IOMaskSnapshot, redo: IOMaskSnapshot) {
        applySnapshot(snapshot)
        registerUndo(previous: redo, current: snapshot)
    }

    func applySnapshot(_ snapshot: IOMaskSnapshot) {
        masks = snapshot.masks
        selectedMaskIndices = snapshot.selectedMaskIndices.filter { snapshot.masks.indices.contains($0) }
        if let selectedMaskIndex = snapshot.selectedMaskIndex, snapshot.masks.indices.contains(selectedMaskIndex) {
            self.selectedMaskIndex = selectedMaskIndex
        } else {
            self.selectedMaskIndex = selectedMaskIndices.sorted().first
        }
        occlusionMode = snapshot.masks.contains(where: \.occludesInactive) ? .hideAllGuessOne : .hideOneGuessOne
    }
}

// MARK: - Geometry and colour helpers

extension ImageOcclusionWorkspaceModel {
    func groupedSelectionIndices(for index: Int, in masks: [IOMask]? = nil) -> Set<Int> {
        let resolvedMasks = masks ?? self.masks
        guard resolvedMasks.indices.contains(index) else { return [] }
        guard let ordinal = resolvedMasks[index].serializationOrdinal else {
            return [index]
        }
        return Set(resolvedMasks.indices.filter { resolvedMasks[$0].serializationOrdinal == ordinal })
    }

    func nextAvailableOrdinal(in masks: [IOMask], reserved: Set<Int> = []) -> Int {
        let currentMax = masks.compactMap(\.serializationOrdinal).max() ?? 0
        var candidate = currentMax + 1
        while reserved.contains(candidate) {
            candidate += 1
        }
        return candidate
    }

    func color(from hex: String?, fallback: Color) -> Color {
        guard let hex, let color = UIColor(amgiHex: hex) else {
            return fallback
        }
        return Color(uiColor: color)
    }

    func hexString(for color: Color) -> String {
        UIColor(color).amgiHexString(includeAlpha: true)
    }
}
#endif
