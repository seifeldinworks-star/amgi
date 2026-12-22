//
//  MediaCheckModelTests.swift
//  SettingsFeatureTests
//

import AnkiClients
import Dependencies
import Testing
@testable import SettingsFeature

@MainActor
struct MediaCheckModelTests {
    private struct Failure: Error {}

    @Test func aFailedCheckAfterwardsDoesNotCallTheChangeFailed() async {
        await withDependencies {
            $0.mediaClient.trashMediaFiles = { _ in }
            $0.mediaClient.checkMedia = { throw Failure() }
        } operation: {
            let model = MediaCheckModel()
            await model.trashUnused(filenames: ["a.jpg"])
            #expect(model.showActionAlert)
            #expect(!model.actionFailed)
        }
    }
}
