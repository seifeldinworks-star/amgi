//
//  AddImageOcclusionModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

#if canImport(UIKit)
import AnkiBackend
import AnkiKit
import AnkiClients
import AnkiServices
import Dependencies
import PhotosUI
import SwiftUI
import Theme
import UIKit

/// Data state + load/save logic for the Add Image Occlusion form. The View
/// owns the modal chrome, the photo picker selection, and the occlusion
/// editor cover; the model owns deck loading, image ingestion, and the note
/// write so the form stays testable and the View stays thin.
@Observable
@MainActor
final class AddImageOcclusionModel {
    var decks: [DeckInfo] = []
    var selectedDeckId: DeckID
    var selectedImage: UIImage?
    var masks: [IOMask] = []
    var header: String = ""
    var backExtra: String = ""
    var tagsText: String = ""
    var isSaving = false
    var errorMessage: String?
    var imageURL: URL?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.decksService) private var decksService
    @ObservationIgnored @Dependency(\.imageOcclusionClient) private var client
    @ObservationIgnored private let preselectedDeckId: DeckID?

    init(preselectedDeckId: DeckID? = nil) {
        self.preselectedDeckId = preselectedDeckId
        self.selectedDeckId = preselectedDeckId ?? DeckID(0)
    }

    /// In Anki's IO notetype, occlusions are the first required field; header
    /// is a later optional field.
    var canSave: Bool {
        selectedDeckId.rawValue != 0 && selectedImage != nil && imageURL != nil && IOMask.makesCards(masks)
    }

    var hasUnsavedChanges: Bool {
        selectedImage != nil || !masks.isEmpty
            || !header.isEmpty || !backExtra.isEmpty || !tagsText.isEmpty
    }

    func loadDecks() async {
        decks = (try? await deckClient.fetchAll()) ?? []

        if let preselectedDeckId, decks.contains(where: { $0.id == preselectedDeckId }) {
            selectedDeckId = preselectedDeckId
            return
        }

        let service = decksService
        if let currentDeckId = try? await backendOffload({ try service.getCurrentDeck() }).id,
           decks.contains(where: { $0.id == currentDeckId }) {
            selectedDeckId = currentDeckId
            return
        }

        if let firstDeck = decks.first {
            selectedDeckId = firstDeck.id
        }
    }

    nonisolated static let maxImageEdge: CGFloat = 2048

    nonisolated static func imageFit(for size: CGSize) -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > maxImageEdge, longest > 0 else { return size }
        let scale = maxImageEdge / longest
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    nonisolated static func fittedForStorage(_ image: UIImage) async -> (UIImage, Data?) {
        let fitted = await image.byPreparingThumbnail(ofSize: imageFit(for: image.size)) ?? image
        return (fitted, fitted.jpegData(compressionQuality: 0.92))
    }

    func loadImage(from item: PhotosPickerItem?) async {
        guard let item else { return }
        errorMessage = nil
        // The image and masks on screen stay until the new image is ready.
        guard let data = try? await item.loadTransferable(type: Data.self),
              let (image, url) = await Self.storedImage(from: data) else {
            errorMessage = L("Couldn't load this image. Choose another one.")
            return
        }
        masks = []
        selectedImage = image
        imageURL = url
    }

    /// The image and the temporary file it is added from. Off the main actor:
    /// re-encoding a full-resolution photo there froze the UI.
    @concurrent private nonisolated static func storedImage(from data: Data) async -> (UIImage, URL)? {
        guard let image = UIImage(data: data) else { return nil }
        let (fitted, jpeg) = await fittedForStorage(image)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("io_pick_\(UUID().uuidString).jpg")
        guard let jpeg, (try? jpeg.write(to: url)) != nil else { return nil }
        return (fitted, url)
    }

    /// Persist the image-occlusion note. Returns whether the write succeeded;
    /// on failure `errorMessage` carries the reason.
    func save() async -> Bool {
        guard selectedDeckId.rawValue != 0 else {
            // Returning bare made Save do nothing at all with no
            // explanation, unlike the two guards below it.
            errorMessage = L("Choose a deck before saving.")
            return false
        }
        guard let url = imageURL else {
            errorMessage = L("Image is missing.")
            return false
        }
        guard IOMask.makesCards(masks) else {
            errorMessage = L("Add at least one mask before saving.")
            return false
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let occlusions = IOMask.occlusionText(for: masks)
        let tags = tagsText.split(separator: " ").map(String.init).filter { !$0.isEmpty }

        do {
            try await client.addNote(url, occlusions, header, backExtra, tags, selectedDeckId, NotetypeID(0))
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
#endif
