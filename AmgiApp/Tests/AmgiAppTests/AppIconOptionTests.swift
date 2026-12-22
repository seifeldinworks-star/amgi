#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import SettingsFeature

@Suite struct AppIconOptionTests {
    @Test func everyAlternateIsRegisteredInTheBuiltApp() throws {
        let icons = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates = try #require(icons["CFBundleAlternateIcons"] as? [String: Any])
        #expect(Set(alternates.keys) == Set(AppIconOption.allCases.compactMap(\.alternateName)))
    }

    @Test func premiumIsThePrimaryIcon() throws {
        let icons = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let primary = try #require(icons["CFBundlePrimaryIcon"] as? [String: Any])
        #expect(primary["CFBundleIconName"] as? String == "Premium")
        #expect(AppIconOption.standard.previewName == "Premium")
    }

    // A picture its module doesn't list builds fine and draws an empty box.
    @Test func iconPicturesShipInTheApp() throws {
        let sync = try moduleBundle("SyncFeature")
        #expect(UIImage(named: "WelcomeIcon", in: sync, with: nil) != nil)
        let settings = try moduleBundle("SettingsFeature")
        for option in AppIconOption.allCases {
            #expect(UIImage(named: option.previewName, in: settings, with: nil) != nil, "\(option)")
        }
    }

    private func moduleBundle(_ module: String) throws -> Bundle {
        try #require(Bundle.main.url(forResource: "AmgiFeatures_\(module)", withExtension: "bundle").flatMap(Bundle.init))
    }

    @Test func roundTripsThroughTheSystemName() {
        for option in AppIconOption.allCases {
            #expect(AppIconOption(alternateName: option.alternateName) == option)
        }
    }

    @Test func unknownSystemNameFallsBackToDefault() {
        #expect(AppIconOption(alternateName: "Retired") == .standard)
    }
}
#endif
