//
//  LookupAudioSupport.swift
//  ReaderFeature
//
//  Created by Vladimir Gusev on 05.05.2026.
//

import AVFoundation
import Foundation
import Sharing
import Theme

enum LookupAudioPlaybackMode: String, CaseIterable, Identifiable, Sendable {
    case interrupt
    case duck
    case mix

    var id: String { rawValue }

    var label: String {
        switch self {
        case .interrupt: return L("Interrupt other audio")
        case .duck: return L("Duck other audio")
        case .mix: return L("Mix with other audio")
        }
    }
}

extension SharedReaderKey where Self == AppStorageKey<LookupAudioPlaybackMode>.Default {
    static var popupAudioPlaybackMode: Self {
        Self[.appStorage("reader_pref_popup_audio_playback_mode"), default: .interrupt]
    }
}

enum LookupAudioDefaults {
    static let defaultTemplate = "https://hoshi-reader.manhhaoo-do.workers.dev/?term={term}&reading={reading}"

    static func resolvedTemplate(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultTemplate : trimmed
    }
}

/// Single shared AVPlayer-backed actor. One playback at a time — starting a
/// new entry's audio cancels the previous one, matching DreamAfar's UX
/// where the play button is a "play this term now" affordance not a
/// queue. Audio session lifecycle (activate/deactivate) is owned here so
/// callers don't have to coordinate it.
actor LookupAudioPlayer {
    static let shared = LookupAudioPlayer()

    private var player: AVPlayer?
    private var playToEndObserver: (any NSObjectProtocol)?
    private var failedToEndObserver: (any NSObjectProtocol)?

    func play(url: URL, mode: LookupAudioPlaybackMode) {
        stopPlayback(deactivateSession: false)

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: categoryOptions(for: mode))
            try session.setActive(true, options: [])
        } catch {
            return
        }

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.player = player

        playToEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: nil
        ) { [weak self] _ in
            Task { await self?.stop() }
        }

        failedToEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: nil
        ) { [weak self] _ in
            Task { await self?.stop() }
        }

        player.play()
    }

    func stop() {
        stopPlayback(deactivateSession: true)
    }
}

private extension LookupAudioPlayer {
    func stopPlayback(deactivateSession: Bool) {
        player?.pause()
        player = nil

        if let playToEndObserver {
            NotificationCenter.default.removeObserver(playToEndObserver)
            self.playToEndObserver = nil
        }
        if let failedToEndObserver {
            NotificationCenter.default.removeObserver(failedToEndObserver)
            self.failedToEndObserver = nil
        }

        if deactivateSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    func categoryOptions(for mode: LookupAudioPlaybackMode) -> AVAudioSession.CategoryOptions {
        switch mode {
        case .interrupt: return []
        case .duck: return [.mixWithOthers, .duckOthers]
        case .mix: return [.mixWithOthers]
        }
    }
}

/// Resolves an audio URL for a term/reading by templating the user's
/// configured source endpoint and decoding the Yomichan-style
/// `audioSourceList` response. First successful response wins.
enum LookupAudioResolver {
    private struct AudioSourceResponse: Decodable {
        struct Item: Decodable {
            var name: String
            var url: String
        }
        var type: String
        var audioSources: [Item]
    }

    /// Everything but these is escaped: a `&` or `+` in a word is not the URL's own.
    private static let valueCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func url(term: String, reading: String?, template: String) -> URL? {
        func escaped(_ value: String) -> String {
            value.addingPercentEncoding(withAllowedCharacters: valueCharacters) ?? value
        }
        return URL(string: LookupAudioDefaults.resolvedTemplate(template)
            .replacingOccurrences(of: "{term}", with: escaped(term))
            .replacingOccurrences(of: "{reading}", with: escaped(reading ?? term)))
    }

    static func resolve(
        term: String,
        reading: String?,
        template: String
    ) async -> URL? {
        guard let url = url(term: term, reading: reading, template: template) else { return nil }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let response = try JSONDecoder().decode(AudioSourceResponse.self, from: data)
            guard response.type == "audioSourceList",
                  let first = response.audioSources.first,
                  let resolved = URL(string: first.url) else {
                return nil
            }
            return resolved
        } catch {
            return nil
        }
    }
}
