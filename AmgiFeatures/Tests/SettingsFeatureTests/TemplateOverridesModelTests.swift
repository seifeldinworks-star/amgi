//
//  TemplateOverridesModelTests.swift
//  SettingsFeatureTests
//

import AnkiClients
import AnkiKit
import Dependencies
import Testing
@testable import SettingsFeature

@MainActor
struct TemplateOverridesModelTests {
    private struct Gone: Error {}

    @Test func namesTheTemplatesItCanFind() async {
        await withDependencies {
            $0.notetypesClient.get = { id in
                guard id == NotetypeID(1) else { throw Gone() }
                var notetype = Notetype()
                notetype.name = "Basic"
                var template = Notetype.Template()
                template.name = "Forward"
                notetype.templates = [template]
                return notetype
            }
        } operation: {
            let model = TemplateOverridesModel()
            await model.loadNames(for: ["1:0", "1:4", "2:0", "nonsense"])
            #expect(model.names == ["1:0": "Basic · Forward", "1:4": "Basic · Card 5"])
        }
    }
}
