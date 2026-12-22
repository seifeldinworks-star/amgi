//
//  AddImageOcclusionModelTests.swift
//  BrowseFeatureTests
//

import PhotosUI
import SwiftUI
import Testing
import UIKit
@testable import BrowseFeature

@MainActor
struct AddImageOcclusionModelTests {
    @Test func aPhotoThatDoesNotLoadKeepsTheImageAndItsMasks() async {
        let model = AddImageOcclusionModel()
        let image = UIImage()
        model.selectedImage = image
        model.draft.masks = [.rect(left: 0, top: 0, width: 1, height: 1, extras: [:])]

        await model.loadImage(from: PhotosPickerItem(itemIdentifier: "missing"))

        #expect(model.selectedImage === image)
        #expect(model.draft.masks.count == 1)
        #expect(model.errorMessage != nil)
    }
}
