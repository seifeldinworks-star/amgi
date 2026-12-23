//
//  CardGestures.swift
//  ReviewFeature
//

import Foundation
package import Sharing
import SwiftUI
import Theme
import UIKit

/// What a finger can do on a card besides scrolling it.
package enum CardGesture: String, CaseIterable, Sendable {
    case swipeLeft, swipeRight, swipeUp, swipeDown
    /// The left, middle and right third of the card.
    case tapLeft, tapMiddle, tapRight

    package static let swipes: [Self] = [.swipeLeft, .swipeRight, .swipeUp, .swipeDown]
    package static let taps: [Self] = [.tapLeft, .tapMiddle, .tapRight]

    /// `position` runs from 0 at the left edge to 1 at the right.
    static func tap(at position: CGFloat) -> Self {
        position < 1 / 3 ? .tapLeft : position < 2 / 3 ? .tapMiddle : .tapRight
    }

    /// Nil for a tap.
    var direction: UISwipeGestureRecognizer.Direction? {
        switch self {
        case .swipeLeft: .left
        case .swipeRight: .right
        case .swipeUp: .up
        case .swipeDown: .down
        case .tapLeft, .tapMiddle, .tapRight: nil
        }
    }

    var isVertical: Bool { self == .swipeUp || self == .swipeDown }

    package var title: String {
        switch self {
        case .swipeLeft: L("Swipe left")
        case .swipeRight: L("Swipe right")
        case .swipeUp: L("Swipe up")
        case .swipeDown: L("Swipe down")
        case .tapLeft: L("Tap on the left")
        case .tapMiddle: L("Tap in the middle")
        case .tapRight: L("Tap on the right")
        }
    }
}

package enum CardGestureAction: String, CaseIterable, Sendable {
    case nothing, showAnswer, again, hard, good, easy, undo, replayAudio, editNote, cardInfo, bury, suspend

    package var title: String {
        switch self {
        case .nothing: L("Nothing")
        case .showAnswer: L("Show Answer")
        case .again: L("Again")
        case .hard: L("Hard")
        case .good: L("Good")
        case .easy: L("Easy")
        case .undo: L("Undo")
        case .replayAudio: L("Replay Audio")
        case .editNote: L("Edit Note")
        case .cardInfo: L("Card Info")
        case .bury: L("Bury Card Until Tomorrow")
        case .suspend: L("Suspend Card")
        }
    }
}

// MARK: - Setting

/// The action the user chose for each gesture, saved as "swipeLeft=again,…".
package struct CardGestureMap: RawRepresentable, Equatable, Sendable {
    private var chosen: [CardGesture: CardGestureAction] = [:]

    package init() {}

    package init(rawValue: String) {
        for entry in rawValue.split(separator: ",") {
            let parts = entry.split(separator: "=").map(String.init)
            guard parts.count == 2, let gesture = CardGesture(rawValue: parts[0]),
                  let action = CardGestureAction(rawValue: parts[1]) else { continue }
            chosen[gesture] = action
        }
    }

    package var rawValue: String {
        chosen.map { "\($0.key.rawValue)=\($0.value.rawValue)" }.sorted().joined(separator: ",")
    }

    package subscript(gesture: CardGesture) -> CardGestureAction {
        get { chosen[gesture] ?? Self.standard(for: gesture) }
        set { chosen[gesture] = newValue }
    }

    private static func standard(for gesture: CardGesture) -> CardGestureAction {
        switch gesture {
        case .swipeLeft: .again
        case .swipeRight: .good
        case .swipeUp: .easy
        case .swipeDown: .hard
        case .tapLeft, .tapMiddle, .tapRight: .showAnswer
        }
    }
}

extension SharedReaderKey where Self == AppStorageKey<Bool>.Default {
    package static var usesCardGestures: Self {
        Self[.appStorage("review_pref_uses_card_gestures"), default: false]
    }
}

extension SharedReaderKey where Self == AppStorageKey<CardGestureMap>.Default {
    package static var cardGestureMap: Self {
        Self[.appStorage("review_pref_card_gestures"), default: CardGestureMap()]
    }
}

// MARK: - Cards drawn by SwiftUI

extension View {
    /// Apply this to the scroll view of a card. A card's page has its own way,
    /// in `CardWebViewCoordinator`.
    func cardGestures(
        _ gestures: Set<CardGesture>, bottomInset: CGFloat, perform: @escaping (CardGesture) -> Void
    ) -> some View {
        modifier(CardGestureModifier(gestures: gestures, bottomInset: bottomInset, perform: perform))
    }
}

private struct CardGestureModifier: ViewModifier {
    let gestures: Set<CardGesture>
    /// The height of the buttons over the card.
    let bottomInset: CGFloat
    let perform: (CardGesture) -> Void

    @State private var size = CGSize.zero
    @State private var isScrollable = false

    func body(content: Content) -> some View {
        if gestures.isEmpty {
            content
        } else {
            content
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .onScrollGeometryChange(for: Bool.self) { scroll in
                    let insets = scroll.contentInsets.top + scroll.contentInsets.bottom
                    return scroll.contentSize.height + insets > scroll.containerSize.height + CardScrolling.slack
                } action: { _, scrollable in
                    isScrollable = scrollable
                }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { tap in
                    guard size.width > 0 else { return }
                    take(.tap(at: tap.location.x / size.width), at: tap.location)
                })
                .gesture(CardSwipe(swipe: .swipeLeft, onSwipe: take))
                .gesture(CardSwipe(swipe: .swipeRight, onSwipe: take))
                .gesture(CardSwipe(swipe: .swipeUp, onSwipe: take))
                .gesture(CardSwipe(swipe: .swipeDown, onSwipe: take))
        }
    }

    private func take(_ gesture: CardGesture, at point: CGPoint) {
        guard gestures.contains(gesture), point.y < size.height - bottomInset else { return }
        if gesture.isVertical, isScrollable { return }
        perform(gesture)
    }
}

enum CardScrolling {
    /// Points by which a card may be higher than the screen and still count as
    /// one that does not scroll.
    static let slack: CGFloat = 8
}

/// UIKit's swipe, because it works along with the scroll view underneath.
private struct CardSwipe: UIGestureRecognizerRepresentable {
    let swipe: CardGesture
    let onSwipe: (CardGesture, CGPoint) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UISwipeGestureRecognizer {
        let recognizer = UISwipeGestureRecognizer()
        if let direction = swipe.direction { recognizer.direction = direction }
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UISwipeGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        onSwipe(swipe, context.converter.localLocation)
    }
}
