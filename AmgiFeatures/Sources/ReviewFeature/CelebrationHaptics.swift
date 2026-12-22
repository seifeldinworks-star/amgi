//
//  CelebrationHaptics.swift
//  ReviewFeature
//

import CoreHaptics
import OSLog
import AppCore
import ReviewCore

/// Vibration patterns made for each celebration; the system's own ones are all
/// a single knock.
@MainActor
final class CelebrationHaptics {
    private var engine: CHHapticEngine?

    func play(_ celebration: Celebration) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try engine ?? CHHapticEngine()
            // Card sounds keep the audio session to themselves.
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = true
            self.engine = engine
            try engine.start()
            let pattern = try CHHapticPattern(events: Self.events(for: celebration), parameters: [])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            Log.review.error("Haptics failed: \(error)")
        }
    }

    static func events(for celebration: Celebration) -> [CHHapticEvent] {
        switch celebration {
        case .combo(let count): rise(knocks: min(2 + count / 10, 6), every: 0.07)
        case .streak where !celebration.isBig: rise(knocks: 3, every: 0.12)
        case .streak, .goal:
            [swell(for: 0.5)] + [0.55, 0.7, 0.85].map { knock(at: $0, intensity: 1, sharpness: 0.6) }
                + rise(knocks: 8, every: 0.05, from: 1.05)
        }
    }

    /// Light knocks that grow stronger and brighter.
    private static func rise(knocks: Int, every gap: TimeInterval, from start: TimeInterval = 0) -> [CHHapticEvent] {
        (0..<knocks).map { index in
            let strength = Float(index + 1) / Float(knocks)
            return knock(at: start + Double(index) * gap, intensity: 0.4 + 0.6 * strength, sharpness: 0.3 + 0.6 * strength)
        }
    }

    private static func knock(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time)
    }

    private static func swell(for duration: TimeInterval) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.6),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2),
            CHHapticEventParameter(parameterID: .attackTime, value: Float(duration)),
        ], relativeTime: 0, duration: duration)
    }
}
