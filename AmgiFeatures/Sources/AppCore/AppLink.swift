//
//  AppLink.swift
//  AppCore
//

package import Foundation

/// A link that opens one place in the app. Widgets, notifications and
/// shortcuts already on the phone hold these addresses, so they must keep
/// working.
package enum AppLink: Hashable, Sendable {
    /// Study a deck: `amgi://review?deckId=42`.
    case review(deckID: Int64)
    /// The word of the day: `amgi://word?profile=main&note=42`.
    case word(WordSpotlightLink)
    /// Its settings: `amgi://word-settings`.
    case wordSettings

    package init?(url: URL) {
        guard url.scheme == "amgi" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        switch url.host {
        case "review":
            guard let deckID = value("deckId").flatMap(Int64.init) else { return nil }
            self = .review(deckID: deckID)
        case "word":
            guard let profile = value("profile"), !profile.isEmpty,
                  let noteID = value("note").flatMap(Int64.init), noteID > 0 else { return nil }
            self = .word(WordSpotlightLink(profileID: profile, noteID: noteID))
        case "word-settings":
            self = .wordSettings
        default:
            return nil
        }
    }

    package var url: URL? {
        var components = URLComponents()
        components.scheme = "amgi"
        switch self {
        case .review(let deckID):
            components.host = "review"
            components.queryItems = [URLQueryItem(name: "deckId", value: String(deckID))]
        case .word(let link):
            components.host = "word"
            components.queryItems = [
                URLQueryItem(name: "profile", value: link.profileID),
                URLQueryItem(name: "note", value: String(link.noteID)),
            ]
        case .wordSettings:
            components.host = "word-settings"
        }
        return components.url
    }
}
