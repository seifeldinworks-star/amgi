//
//  CardWebViewCoordinator+Gestures.swift
//  ReviewFeature
//

import UIKit
import WebKit

/// Swipes and taps on a card's page. The recognizers belong to the web view, so
/// a card cannot rate itself with a made-up touch. It is only asked whether it
/// had a use for a real one.
extension CardWebViewCoordinator: UIGestureRecognizerDelegate {
    func addGestures(to webView: WKWebView) {
        let swipes = CardGesture.swipes.compactMap(\.direction).map { direction -> UIGestureRecognizer in
            let recognizer = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
            recognizer.direction = direction
            return recognizer
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        gestureRecognizers = swipes + [tap]
        for recognizer in gestureRecognizers {
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesEnded = false
            recognizer.isEnabled = !gestures.isEmpty
            webView.addGestureRecognizer(recognizer)
        }
    }

    /// Scrolling, selecting and tapping in the page go on as always.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }

    @objc private func swiped(_ recognizer: UISwipeGestureRecognizer) {
        guard let webView = recognizer.view as? WKWebView,
              let gesture = CardGesture.swipes.first(where: { $0.direction == recognizer.direction }) else { return }
        // Where the swipe began.
        let point = recognizer.location(in: webView)
        Task { await take(gesture, at: point, in: webView) }
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard let webView = recognizer.view as? WKWebView, webView.bounds.width > 0 else { return }
        let point = recognizer.location(in: webView)
        Task {
            // The page gets the tap as well, and may open a hint with it.
            try? await Task.sleep(for: .milliseconds(60))
            await take(.tap(at: point.x / webView.bounds.width), at: point, in: webView)
        }
    }

    /// Reports a gesture to the screen, unless the page needs the touch itself.
    func take(_ gesture: CardGesture, at point: CGPoint, in webView: WKWebView) async {
        let scroll = webView.scrollView
        let inset = scroll.adjustedContentInset
        guard gestures.contains(gesture), point.y < webView.bounds.height - bottomInset,
              // Pinched larger, a finger moves the card around.
              scroll.zoomScale <= scroll.minimumZoomScale * 1.01 else { return }
        let height = scroll.contentSize.height + inset.top + inset.bottom
        if gesture.isVertical, height > scroll.bounds.height + CardScrolling.slack { return }

        let card = lastContentSignature
        let isFree = try? await webView.callAsyncJavaScript(
            "return isTap ? amgiTapIsFree(x, y) : amgiSwipeIsFree(x, y, sideways)",
            arguments: [
                "isTap": gesture.direction == nil, "sideways": !gesture.isVertical,
                "x": Double(point.x - inset.left), "y": Double(point.y - inset.top),
            ],
            in: nil, contentWorld: .page
        ) as? Bool
        guard isFree == true, card == lastContentSignature else { return }
        onEvent(.gesture(gesture))
    }
}
