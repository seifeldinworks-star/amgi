//
//  VoiceBar.swift
//  ReviewFeature
//

import AppCore
import BrowseFeature
import ReviewCore
import Sharing
import SwiftUI
import Theme

/// Say the card aloud, then compare: record, play it back, play the card.
/// A recording belongs to the card on screen and is gone with it.
struct VoiceBar: View {
    let session: ReviewSession
    let onClose: () -> Void

    @Shared(.playAudioInSilentMode) private var playAudioInSilentMode
    @Environment(\.palette) private var palette
    @State private var recorder = VoiceRecorder()
    @State private var clip: URL?

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Button(action: toggleRecording) {
                HStack(spacing: AmgiSpacing.xs) {
                    Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                    if let start = recorder.recordingStartedAt {
                        Text(start, style: .timer).monospacedDigit()
                    } else {
                        Text("Record", bundle: .module)
                    }
                }
                .label()
            }
            .buttonStyle(AmgiFilledButtonStyle(palette.fill(.danger)))
            .disabled(recorder.isStarting)

            if let clip, !recorder.isRecording {
                Button { recorder.togglePlayback(clip) } label: {
                    Label(L("My voice"), systemImage: recorder.playingURL == nil ? "play.fill" : "stop.fill").label()
                }
                .buttonStyle(AmgiFilledButtonStyle(palette.fill(.mature)))
                Button {
                    recorder.stopPlayback()
                    session.bumpReplayRequest()
                } label: {
                    Label(L("Card"), systemImage: "speaker.wave.2.fill").label()
                }
                .buttonStyle(AmgiFilledButtonStyle(palette.fill(.info)))
            }
            Spacer(minLength: 0)
            Button(L("Close"), systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .foregroundStyle(palette.textSecondary)
        }
        .padding(.horizontal)
        .padding(.top, AmgiSpacing.sm)
        .onAppear { recorder.onEndedEarly = { keep($0.url) } }
        .onChange(of: session.reviewStartTime) { _, _ in discard() }
        .onChange(of: recorder.isRecording || recorder.playingURL != nil) { _, busy in
            // The recorder takes the sound session for itself and lets it go.
            if !busy { ReviewAudioSession.apply(playInSilent: playAudioInSilentMode) }
        }
        .onDisappear(perform: discard)
        .alert(L("Couldn't Record"), isPresented: Binding(
            get: { recorder.failure == .permissionDenied || recorder.failure == .couldNotStart },
            set: { if !$0 { recorder.failure = nil } }
        )) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text("Allow the microphone for Meynert in the Settings app, then try again.", bundle: .module)
        }
    }

    private func toggleRecording() {
        if recorder.isRecording {
            if let recorded = recorder.stop() { keep(recorded.url) }
        } else {
            session.bumpStopAudioRequest()
            Task { await recorder.start(fieldIndex: 0) }
        }
    }

    private func keep(_ url: URL) {
        removeClip()
        clip = url
    }

    private func discard() {
        recorder.cancel()
        removeClip()
    }

    private func removeClip() {
        if let clip { try? FileManager.default.removeItem(at: clip) }
        clip = nil
    }
}

private extension View {
    func label() -> some View {
        amgiFont(.captionBold)
            .lineLimit(1)
            .padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.sm)
    }
}
