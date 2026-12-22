import AppCore
import Dependencies
import Foundation
import Reader
import Sharing
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import ReaderDictionary
@testable import ReaderFeature
@testable import ReviewFeature

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct DictionaryPopupPathTests {
    @Test(arguments: [1, 2, 16])
    func cardTapOpensNativeLookupPopup(scanLength: Int) async throws {
        let profileID = "popup-path-" + UUID().uuidString
        let directory = try #require(FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first).appendingPathComponent("ReaderDictionaries").appendingPathComponent(profileID)
        defer { try? FileManager.default.removeItem(at: directory) }
        let runtime = DictionaryLookupRuntime(configStore: .testValue, profileID: profileID)
        let archive = try #require(Bundle(for: DictionaryPopupFixture.self)
            .url(forResource: "scan-length", withExtension: "zip"))
        _ = try await runtime.importArchive(at: archive, kind: .term, requiresSecurityScope: false)
        let suite = "popup-prefs-" + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(scanLength, forKey: ReaderPreferences.Keys.dictionaryScanLength)
        preferences.set(1, forKey: ReaderPreferences.Keys.dictionaryMaxResults)

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        var matched: String?
        var tappedQuery: String?
        var tapCount = 0
        let card = CardWebView(
            html: "<p><ruby>先生<rt>せんせい</rt></ruby>は来た。</p>",
            autoplayEnabled: false, lookupPopupEnabled: true,
            dictionaryScanLength: preferences.integer(forKey: ReaderPreferences.Keys.dictionaryScanLength),
            onEvent: { event in
                guard case .lookup(let query, let sentence) = event else { return }
                tapCount += 1
                tappedQuery = query
                let popup = withDependencies {
                    $0.defaultAppStorage = preferences
                    $0.dictionaryLookupClient.lookup = { query, limit, length in
                        try await runtime.lookup(query, maxResults: limit, scanLength: length)
                    }
                } operation: {
                    LookupPopupView(initialQuery: query, sentence: sentence,
                                    onMatched: { matched = $0 }, onDismiss: {})
                }
                window.rootViewController?.present(UIHostingController(rootView: popup), animated: false)
            }
        )
        let coordinator = card.makeCoordinator()
        let webView = card.makeWebView(coordinator: coordinator)
        window.rootViewController?.view = webView
        defer { CardWebView.dismantleWebView(webView, coordinator: coordinator) }
        card.updateWebView(webView, coordinator: coordinator)
        try #require(try await wait {
            try await webView.evaluateJavaScript("""
                !!document.querySelector('#qa ruby') &&
                Date.now() - amgiCardState().renderedAt >= 300
                """) as? Bool == true
        })
        _ = try await webView.evaluateJavaScript("""
            (() => {
                const node = document.querySelector('#qa ruby').firstChild;
                const range = document.createRange();
                range.setStart(node, 0); range.setEnd(node, 1);
                const rect = range.getBoundingClientRect();
                document.querySelector('#qa ruby').dispatchEvent(new MouseEvent('click', {
                    bubbles: true, clientX: rect.left + rect.width / 2, clientY: rect.top + rect.height / 2
                }));
            })()
            """)
        try #require(try await wait { tapCount > 0 })
        try #require(tappedQuery != nil)
        try #require(try await wait { matched != nil })
        let expected = scanLength == 1 ? "先" : "先生"
        #expect(tappedQuery?.hasPrefix(expected) == true)
        #expect(matched == expected)
        #expect(window.rootViewController?.presentedViewController is UIHostingController<LookupPopupView>)
        window.rootViewController?.dismiss(animated: false)
    }

    @Test func templateTapsDoNotStealOrdinaryTextLookup() async throws {
        var queries: [String] = []
        let card = CardWebView(
            html: "<p id='word'>先生</p><div hidden id='hint'>Hint</div><span id='timer'>0</span>",
            autoplayEnabled: false, lookupPopupEnabled: true,
            onEvent: { if case .lookup(let query, _) = $0 { queries.append(query) } }
        )
        let coordinator = card.makeCoordinator()
        let web = card.makeWebView(coordinator: coordinator)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.rootViewController?.view = web
        window.isHidden = false
        defer {
            window.isHidden = true
            CardWebView.dismantleWebView(web, coordinator: coordinator)
        }
        // The view starts on another card, whose events are not these.
        CardWebView(html: "<p>Before</p>", autoplayEnabled: false).updateWebView(web, coordinator: coordinator)
        card.updateWebView(web, coordinator: coordinator)
        try #require(try await wait {
            try await web.evaluateJavaScript("!!document.getElementById('word') && Date.now() - amgiCardState().renderedAt >= 300") as? Bool == true
        })
        _ = try await web.callAsyncJavaScript("""
            const word = document.getElementById('word');
            async function tap() {
                const range = document.createRange();
                range.setStart(word.firstChild, 0);
                range.setEnd(word.firstChild, 1);
                const rect = range.getBoundingClientRect();
                word.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true,
                    clientX: rect.left + rect.width / 2, clientY: rect.top + rect.height / 2 }));
                await new Promise(resolve => setTimeout(resolve, 0));
            }
            window.tapWord = tap;
            word.addEventListener('click', () => document.getElementById('hint').hidden = false, { once: true });
            await tap();
            window.addEventListener('click', e => e.preventDefault(), { once: true });
            await tap();
            """, arguments: [:], in: nil, contentWorld: .page)
        #expect(queries.isEmpty)
        _ = try await web.callAsyncJavaScript("""
            document.getElementById('word').addEventListener('click', () => document.getElementById('timer').textContent = '1');
            await window.tapWord();
            """, arguments: [:], in: nil, contentWorld: .page)
        try #require(try await wait { !queries.isEmpty })
        #expect(queries.count == 1)
        #expect(queries.first?.hasPrefix("先") == true)
    }

    private func wait(_ condition: () async throws -> Bool) async throws -> Bool {
        for _ in 0..<100 {
            if try await condition() { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}

extension DictionaryPopupPathTests {
    /// Both dictionaries hold a same-length match, so only their order picks the first entry.
    @Test(arguments: [false, true])
    func dictionaryOrderPicksTheFirstEntry(reversed: Bool) async throws {
        let profileID = "order-" + UUID().uuidString
        let directory = try #require(FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first).appendingPathComponent("ReaderDictionaries").appendingPathComponent(profileID)
        defer { try? FileManager.default.removeItem(at: directory) }
        let runtime = DictionaryLookupRuntime(configStore: .testValue, profileID: profileID)
        for name in ["scan-length", "scan-order"] {
            let archive = try #require(Bundle(for: DictionaryPopupFixture.self)
                .url(forResource: name, withExtension: "zip"))
            _ = try await runtime.importArchive(at: archive, kind: .term, requiresSecurityScope: false)
        }
        let state = try await runtime.loadState()
        #expect(state.termDictionaries.count == 2)
        let ordered = reversed ? Array(state.termDictionaries.reversed()) : state.termDictionaries
        _ = try await runtime.reorder(kind: .term, dictionaryIDs: ordered.map(\.id))

        let result = try await runtime.lookup("先生は来た", maxResults: 2, scanLength: 16)
        #expect(result.entries.count == 2)
        #expect(Set(result.entries.compactMap { $0.structuredGlossaries.first?.dictionary }).count == 2)
        #expect(result.entries.first?.structuredGlossaries.first?.dictionary == ordered.first?.title)
    }
}

extension DictionaryPopupPathTests {
    @Test func aLookupWithoutDictionariesSaysThatNoneIsOn() async throws {
        let profileID = "none-" + UUID().uuidString
        let runtime = DictionaryLookupRuntime(configStore: .testValue, profileID: profileID)
        #expect(try await runtime.lookup("word", maxResults: 1, scanLength: 4).noDictionaryIsOn)
    }

    @Test func dictionariesStartFoldedOnlyWhenAskedTo() {
        func opens(collapse: Bool, folded: Set<String>) -> Bool {
            LookupEntryView(
                entry: DictionaryLookupEntry(term: "a"), dictionaryStyles: [:], audioTemplate: "",
                audioPlaybackMode: .mix, styling: LookupEntryStyling(collapseDictionaries: collapse),
                collapsedDictionaries: folded, onSetCollapsed: { _, _ in }, onMakeNote: {}, onLookupRequested: nil
            ).isOpen("JMdict").wrappedValue
        }
        #expect(opens(collapse: false, folded: []))
        #expect(!opens(collapse: false, folded: ["JMdict"]))
        #expect(!opens(collapse: true, folded: []))
    }

    @Test func wordsAreEscapedInTheAudioAddress() {
        let url = LookupAudioResolver.url(term: "R&D+1", reading: nil, template: "https://a.test/?term={term}&reading={reading}")
        #expect(url?.absoluteString == "https://a.test/?term=R%26D%2B1&reading=R%26D%2B1")
    }
}

private final class DictionaryPopupFixture: NSObject {}
