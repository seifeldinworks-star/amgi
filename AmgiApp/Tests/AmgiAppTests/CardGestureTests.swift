//
//  CardGestureTests.swift
//  AmgiAppTests
//

// App-hosted: the card page is loaded from Bundle.main.
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Testing
import UIKit
import WebKit
@testable import ReviewCore
@testable import ReviewFeature

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CardGestureTests {
    // MARK: - Setting

    @Test func choicesSurviveBeingSaved() {
        var map = CardGestureMap()
        #expect(map[.swipeLeft] == .again)
        #expect(map[.tapMiddle] == .showAnswer)
        map[.swipeLeft] = .undo
        map[.tapRight] = .good
        let saved = CardGestureMap(rawValue: map.rawValue)
        #expect(saved == map)
        #expect(saved[.swipeLeft] == .undo)
        #expect(saved[.swipeRight] == .good, "an untouched gesture keeps its standard action")
        #expect(CardGestureMap(rawValue: "swipeLeft=dance,nonsense,tapLeft=undo")[.tapLeft] == .undo)
    }

    @Test func aTapBelongsToAThirdOfTheCard() {
        #expect([0, 0.3, 0.4, 0.6, 0.7, 1].map(CardGesture.tap)
            == [.tapLeft, .tapLeft, .tapMiddle, .tapMiddle, .tapRight, .tapRight])
    }

    // MARK: - Session

    @Test func aRatingGestureShowsTheAnswerFirst() async throws {
        let answered = Tally()
        try await withDependencies { deps in
            let gathers = Tally()
            stubReviewClients(&deps, gathers: gathers) { _ in
                stubQueue([stubCard(1, note: 100), stubCard(2, note: 101)], new: 2)
            }
            deps.schedulerClient.answerReviewCard = { _, rating, _, _ in
                #expect(rating == .good)
                answered.bump()
            }
        } operation: {
            let session = ReviewSession(deckId: DeckID(1))
            session.start()
            try #require(try await wait { !session.isAdvancing && session.currentCardId != nil })

            session.rateByGesture(.good)
            #expect(session.showAnswer)
            #expect(answered.count == 0)
            #expect(!session.isSideSettled, "a second swipe right away must not rate the card")

            session.rateByGesture(.good)
            #expect(session.studyNotice?.kind == .rated(.good))
            try #require(try await wait { !session.isAdvancing })
            #expect(answered.count == 1)
            #expect(session.sessionStats.reviewed == 1)
            #expect(try await wait { session.isSideSettled })
        }
    }

    // MARK: - Page

    /// A card's page of 375 by 600, with buttons over the last 100.
    @MainActor
    private final class Page {
        let coordinator: CardWebViewCoordinator
        let web: WKWebView
        var taken: [CardGesture] = []

        init(coordinator: CardWebViewCoordinator, web: WKWebView) {
            self.coordinator = coordinator
            self.web = web
        }

        func take(_ gesture: CardGesture, x: CGFloat = 180, y: CGFloat = 300) async {
            await coordinator.take(gesture, at: CGPoint(x: x, y: y), in: web)
        }

        /// In the middle of an element.
        func take(_ gesture: CardGesture, on selector: String) async throws {
            let point = try #require(try await web.evaluateJavaScript("""
                (() => {
                    const box = document.querySelector('\(selector)').getBoundingClientRect();
                    return [box.left + box.width / 2, box.top + box.height / 2];
                })()
                """) as? [Double])
            await take(gesture, x: point[0], y: point[1])
        }

        func run(_ script: String) async throws {
            _ = try await web.callAsyncJavaScript(
                script + "; await new Promise(resolve => setTimeout(resolve, 50));",
                arguments: [:], in: nil, contentWorld: .page
            )
        }
    }

    private func withPage(
        _ html: String, lookup: Bool = false, _ body: (Page) async throws -> Void
    ) async throws {
        try await withDependencies { $0.mediaClient.folderURL = { nil } } operation: {
            var report: (CardGesture) -> Void = { _ in }
            let card = CardWebView(
                html: html, autoplayEnabled: false, lookupPopupEnabled: lookup, bottomContentInset: 100,
                gestures: Set(CardGesture.allCases).subtracting([.tapRight]),
                onEvent: { if case .gesture(let gesture) = $0 { report(gesture) } }
            )
            let coordinator = card.makeCoordinator()
            let web = card.makeWebView(coordinator: coordinator)
            let page = Page(coordinator: coordinator, web: web)
            report = { page.taken.append($0) }
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            let controller = UIViewController()
            controller.view.addSubview(web)
            web.frame = CGRect(x: 0, y: 100, width: 375, height: 600)
            window.rootViewController = controller
            window.isHidden = false
            window.layoutIfNeeded()
            defer {
                window.isHidden = true
                CardWebView.dismantleWebView(web, coordinator: coordinator)
            }
            card.updateWebView(web, coordinator: coordinator)
            try #require(try await wait {
                try await web.evaluateJavaScript("!!document.querySelector('#qa *') && !!amgiCardState().renderedAt") as? Bool == true
            })
            // The height of the page reaches the scroll view a little later, and
            // the page ignores clicks for its first 300 milliseconds.
            try await Task.sleep(for: .milliseconds(400))
            try await body(page)
        }
    }

    @Test func aShortCardTakesEverySwipe() async throws {
        try await withPage("<p>Short</p>") { page in
            #expect(page.coordinator.gestureRecognizers.count == 5)
            #expect(page.coordinator.gestureRecognizers.allSatisfy { $0.isEnabled && $0.view === page.web })
            for swipe in CardGesture.swipes { await page.take(swipe) }
            #expect(page.taken == CardGesture.swipes)

            // On the buttons, and without an action.
            await page.take(.swipeLeft, y: 550)
            await page.take(.tapRight, x: 300)
            #expect(page.taken == CardGesture.swipes)
        }
    }

    @Test func aLongCardStillScrolls() async throws {
        try await withPage(String(repeating: "<p>line</p>", count: 80)) { page in
            for swipe in CardGesture.swipes { await page.take(swipe) }
            #expect(page.taken == [.swipeLeft, .swipeRight])
        }
    }

    @Test func aWideTableStillScrollsSideways() async throws {
        let table = """
            <div id='wide' style='overflow-x:auto'><div style='width:900px;height:60px'>x</div></div>
            <p id='text'>Text</p>
            """
        try await withPage(table) { page in
            try await page.take(.swipeLeft, on: "#wide")
            #expect(page.taken.isEmpty)
            try await page.take(.swipeUp, on: "#wide")
            try await page.take(.swipeLeft, on: "#text")
            #expect(page.taken == [.swipeUp, .swipeLeft])
        }
    }

    @Test func tapsTheCardNeedsStayWithTheCard() async throws {
        let html = """
            <p><a id='link' href='https://example.com'>Link</a></p>
            <p><button id='button'>Hint</button></p>
            <p><span id='pointer' style='cursor:pointer'>Hidden</span></p>
            <p id='own'>Opens by itself</p>
            <p id='text'>Plain words</p>
            """
        try await withPage(html) { page in
            for control in ["#link", "#button", "#pointer"] {
                try await page.take(.tapLeft, on: control)
                #expect(page.taken.isEmpty, "\(control) keeps its tap")
            }
            // The card changes itself on a tap that nothing announced.
            try await page.run("""
                const own = document.getElementById('own');
                own.addEventListener('click', () => own.classList.add('open'));
                own.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }))
                """)
            try await page.take(.tapLeft, on: "#own")
            #expect(page.taken.isEmpty)

            try await Task.sleep(for: .milliseconds(600))
            try await page.take(.tapLeft, on: "#text")
            await page.take(.tapMiddle, y: 10)
            #expect(page.taken == [.tapLeft, .tapMiddle])
        }
    }

    @Test func aFoldOutHintKeepsItsTapWhenItMoves() async throws {
        let html = "<details><summary>Hint</summary>Hidden</details><p id='text'>Plain words</p>"
        try await withPage(html) { page in
            try await page.run("document.querySelector('summary').click()")
            // The card is centered, so opening the hint can put other text under the finger.
            try await page.take(.tapLeft, on: "#text")
            #expect(page.taken.isEmpty)
        }
    }

    @Test func selectingAWordComesFirst() async throws {
        try await withPage("<p id='text'>Plain words</p>") { page in
            try await page.run("getSelection().selectAllChildren(document.getElementById('text'))")
            await page.take(.swipeRight)
            await page.take(.tapMiddle)
            #expect(page.taken.isEmpty)
            // The tap that ends a selection is not a tap on the card.
            try await page.run("getSelection().removeAllRanges()")
            await page.take(.tapMiddle)
            #expect(page.taken.isEmpty)
            try await Task.sleep(for: .milliseconds(600))
            await page.take(.tapMiddle)
            #expect(page.taken == [.tapMiddle])
        }
    }

    @Test(arguments: [true, false])
    func aWordIsLookedUpOnlyWhileThatIsOn(lookup: Bool) async throws {
        try await withPage("<p><span id='word'>先生</span></p>", lookup: lookup) { page in
            try await page.take(.tapMiddle, on: "#word")
            #expect(page.taken == (lookup ? [] : [.tapMiddle]))
        }
    }

    private func wait(_ condition: () async throws -> Bool) async throws -> Bool {
        for _ in 0..<200 {
            if try await condition() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
