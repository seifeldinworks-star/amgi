//
//  ScopedValue.swift
//  DecksFeature
//

/// A deck option that can be set in the preset, for one deck, or for one deck
/// today. The most specific one that is set counts.
struct ScopedValue<Value: Equatable>: Equatable {
    enum Scope: Hashable {
        case preset
        case deck
        case today
    }

    private(set) var preset: Value
    private(set) var deck: Value?
    private(set) var today: Value?
    private let savedPreset: Value
    private let savedDeck: Value?
    private let lastToday: Value?

    /// `lastToday` may be from an earlier day, when it no longer counts but is
    /// still offered as the starting point.
    init(preset: Value, deck: Value? = nil, lastToday: Value? = nil, isTodayActive: Bool = false) {
        self.preset = preset
        self.deck = deck
        today = isTodayActive ? lastToday : nil
        savedPreset = preset
        savedDeck = deck
        self.lastToday = lastToday
    }

    /// Changing it works as on the desktop: a value that is now covered goes
    /// back to what is saved, and one that would cover the new scope is removed.
    var scope: Scope {
        get { today != nil ? .today : deck != nil ? .deck : .preset }
        set {
            guard newValue != scope else { return }
            let current = value
            preset = savedPreset
            deck = savedDeck
            today = nil
            switch newValue {
            case .preset: deck = nil
            case .deck: deck = savedDeck ?? current
            case .today: today = lastToday ?? current
            }
        }
    }

    var value: Value {
        get { today ?? deck ?? preset }
        set {
            switch scope {
            case .preset: preset = newValue
            case .deck: deck = newValue
            case .today: today = newValue
            }
        }
    }
}
