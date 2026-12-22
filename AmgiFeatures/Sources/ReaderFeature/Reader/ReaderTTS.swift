//
//  ReaderTTS.swift
//  ReaderFeature
//
//  Created by Vladimir Gusev on 05.05.2026.
//

import AVFoundation
import Foundation

/// Singleton wrapper around `AVSpeechSynthesizer`, so a new utterance preempts
/// whatever was playing. The voice comes from the text's script
/// (Hangul, Kana or Han); anything else uses the system voice.
///
/// `AVSpeechSynthesizer` is not documented thread-safe and is
/// main-thread-affine in practice, so this is isolated rather than
/// `@unchecked Sendable`.
@MainActor
final class ReaderTTS {
    static let shared = ReaderTTS()

    private let synthesizer = AVSpeechSynthesizer()

    private init() {}

    /// Speaks `text` in a voice that matches its script.
    /// Stops any in-flight utterance first so rapid taps don't queue up.
    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        if let bcp47 = Self.scriptSniff(trimmed),
           let voice = AVSpeechSynthesisVoice(language: bcp47) {
            utterance.voice = voice
        }
        synthesizer.speak(utterance)
    }
}

private extension ReaderTTS {
    static func scriptSniff(_ text: String) -> String? {
        for scalar in text.unicodeScalars {
            let v = Int(scalar.value)
            if (0xAC00...0xD7AF).contains(v) { return "ko-KR" }       // Hangul
            if (0x3040...0x30FF).contains(v) { return "ja-JP" }       // Kana
            if (0x3400...0x9FFF).contains(v) { return "zh-CN" }       // Han
        }
        return nil
    }
}
