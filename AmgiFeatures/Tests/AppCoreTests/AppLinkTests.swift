//
//  AppLinkTests.swift
//  AppCoreTests
//

import Foundation
import Testing
@testable import AppCore

struct AppLinkTests {
    /// Widgets and shortcuts already on the phone use these addresses.
    @Test(arguments: [
        (AppLink.review(deckID: 42), "amgi://review?deckId=42"),
        (.word(WordSpotlightLink(profileID: "profile two", noteID: 42)), "amgi://word?profile=profile%20two&note=42"),
        (.wordSettings, "amgi://word-settings"),
    ])
    func eachLinkHasOneAddress(link: AppLink, address: String) throws {
        #expect(link.url?.absoluteString == address)
        #expect(AppLink(url: try #require(URL(string: address))) == link)
    }

    @Test(arguments: [
        "amgi://review", "amgi://review?deckId=x", "https://review?deckId=42",
        "amgi://word?profile=x&note=-1", "https://word?profile=x&note=42", "amgi://word?note=42", "amgi://other",
    ])
    func anythingElseIsRefused(address: String) throws {
        #expect(AppLink(url: try #require(URL(string: address))) == nil)
    }
}
