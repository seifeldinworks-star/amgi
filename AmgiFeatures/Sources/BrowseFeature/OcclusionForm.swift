//
//  OcclusionForm.swift
//  BrowseFeature
//

#if canImport(UIKit)
import SwiftUI
import Theme
import UI
import UIKit

/// What the user fills in for an image occlusion note, new or not.
struct OcclusionDraft: Equatable {
    var masks: [IOMask] = []
    var header = ""
    var backExtra = ""
    var tagsText = ""

    var makesCards: Bool { IOMask.makesCards(masks) }
    var occlusions: String { IOMask.occlusionText(for: masks) }
    var tags: [String] { tagsText.split(separator: " ").map(String.init) }
}

/// The part of the form that adding and editing share.
struct OcclusionFormSections: View {
    let image: UIImage?
    @Binding var draft: OcclusionDraft
    let errorMessage: String?

    @Environment(\.palette) private var palette
    @State private var isEditingMasks = false

    var body: some View {
        if let image {
            Section {
                ImageOcclusionMaskSummaryCard(image: image, masks: draft.masks) {
                    isEditingMasks = true
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                .fullScreenCover(isPresented: $isEditingMasks) {
                    NavigationStack {
                        ImageOcclusionWorkspaceView(title: L("Edit"), image: image, initialMasks: draft.masks) {
                            draft.masks = $0
                        }
                    }
                }
            } header: {
                Text("Masks", bundle: .module)
            } footer: {
                Text("Tap and drag to draw a mask. Drag handles to resize.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }

        Section(L("Content")) {
            TextField(L("Header"), text: $draft.header)
            TextField(L("Extra info shown on the back"), text: $draft.backExtra)
        }

        Section {
            TextField(L("Tags"), text: $draft.tagsText)
        } header: {
            Text("Tags", bundle: .module)
        } footer: {
            Text("Space-separated", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }

        if let errorMessage {
            Section {
                Text(errorMessage)
                    .amgiStatusText(.danger, font: .caption)
            }
        }
    }
}
#endif
