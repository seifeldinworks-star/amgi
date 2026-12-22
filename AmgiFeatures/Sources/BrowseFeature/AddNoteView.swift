//
//  AddNoteView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 30.03.2026.
//

package import SwiftUI
package import AnkiKit
import Theme
import UI
#if canImport(UIKit)
import UIKit
#endif

/// Add Note container: owns the modal chrome (navigation, toolbar, dismissal)
/// and drives an `AddNoteModel` for deck/notetype loading and the note write.
/// The form itself is `AddNoteContent`, bound to the model.
package struct AddNoteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: AddNoteModel
    @Environment(\.scenePhase) private var scenePhase
    #if canImport(UIKit)
    @State private var recorder = VoiceRecorder()
    #endif
    let onSave: () -> Void

    package init(
        preselectedDeckId: DeckID? = nil,
        initialDraft: AddNoteDraft? = nil,
        onSave: @escaping () -> Void
    ) {
        let resolved = preselectedDeckId ?? initialDraft?.deckID.map { DeckID($0) }
        _model = State(initialValue: AddNoteModel(preselectedDeckId: resolved, initialDraft: initialDraft))
        self.onSave = onSave
    }

    package var body: some View {
        NavigationStack {
            content
                .navigationTitle(L("Add Note"))
                .navigationBarTitleDisplayMode(.inline)
                .confirmsDiscardingChanges(
                    model.hasUnsavedChanges || recordingActive, inSheet: true, isBusy: model.isSaving
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Add")) {
                            finishRecording()
                            Task {
                                if await model.save() {
                                    onSave()
                                    dismiss()
                                }
                            }
                        }
                        .disabled(model.isSaving || (!model.canAdd && !recordingActive) || recordingStarting)
                    }
                }
                .task { await model.loadData() }
                .onChange(of: scenePhase) {
                    if scenePhase != .active { finishRecording() }
                    #if canImport(UIKit)
                    if scenePhase == .background { recorder.cancel() }
                    #endif
                }
                .onDisappear {
                    #if canImport(UIKit)
                    recorder.cancel()
                    #endif
                    model.discardAudio()
                }
        }
    }
}

extension AddNoteView {
    @ViewBuilder
    private var content: some View {
        #if canImport(UIKit)
        AddNoteContent(model: model, recorder: recorder)
            .alert(L("Microphone access is off"), isPresented: Binding(
                get: { recorder.failure == .permissionDenied },
                set: { if !$0 { recorder.failure = nil } }
            )) {
                Button(L("Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text("Allow microphone access in Settings to record audio onto cards.", bundle: .module)
            }
            .alert(L("Recording could not start"), isPresented: Binding(
                get: { recorder.failure == .couldNotStart },
                set: { if !$0 { recorder.failure = nil } }
            )) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text("Please try recording again.", bundle: .module)
            }
            .alert(L("Recording ended"), isPresented: Binding(
                get: { recorder.failure == .endedEarly },
                set: { if !$0 { recorder.failure = nil } }
            )) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text("Recording was interrupted or reached the 10-minute limit. The clip so far was kept.", bundle: .module)
            }
            .onAppear {
                recorder.onEndedEarly = { model.attachAudio($0.url, toField: $0.fieldIndex) }
            }
        #else
        AddNoteContent(model: model)
        #endif
    }

    private var recordingActive: Bool {
        #if canImport(UIKit)
        recorder.isRecording
        #else
        false
        #endif
    }

    private var recordingStarting: Bool {
        #if canImport(UIKit)
        recorder.isStarting
        #else
        false
        #endif
    }

    private func finishRecording() {
        #if canImport(UIKit)
        if let clip = recorder.stop() {
            model.attachAudio(clip.url, toField: clip.fieldIndex)
        }
        recorder.stopPlayback()
        #endif
    }
}

// MARK: - AddNoteContent

/// The Add Note form: deck + note-type pickers, the note-type's fields, and a
/// tags field. Bound to an `AddNoteModel`; owns no I/O of its own, so it
/// renders in a `#Preview` from a seeded model.
struct AddNoteContent: View {
    @Bindable var model: AddNoteModel
    #if canImport(UIKit)
    var recorder: VoiceRecorder? = nil
    #endif

    var body: some View {
        Form {
            Section(L("Deck")) {
                Picker(L("Deck"), selection: $model.selectedDeckId) {
                    ForEach(model.decks) { deck in
                        Text(deck.name).tag(deck.id)
                    }
                }
            }

            Section(L("Note Type")) {
                Picker(L("Type"), selection: $model.selectedNotetypeId) {
                    ForEach(model.notetypeNames, id: \.id) { entry in
                        Text(entry.name).tag(entry.id)
                    }
                }
                .disabled(model.isSaving || (recorder?.isRecording ?? false) || (recorder?.isStarting ?? false))
                .onChange(of: model.selectedNotetypeId) {
                    Task { await model.loadFields() }
                }
            }

            NoteDraftSections(fieldNames: model.fieldNames, draft: $model.draft, errorMessage: model.errorMessage) { index in
                #if canImport(UIKit)
                if let recorder {
                    NoteVoiceRecordButton(recorder: recorder, fieldIndex: index) { url in
                        model.attachAudio(url, toField: index)
                    }
                    .disabled(model.isSaving)
                }
                #endif
            } clips: { index in
                #if canImport(UIKit)
                if let recorder, model.fieldAudio.indices.contains(index) {
                    ForEach(Array(model.fieldAudio[index].enumerated()), id: \.element) { clipIndex, url in
                        NoteVoiceClipRow(
                            title: L("Recording \(clipIndex + 1)"),
                            isPlaying: recorder.playingURL == url,
                            onPlay: { recorder.togglePlayback(url) },
                            onDelete: {
                                if recorder.playingURL == url { recorder.stopPlayback() }
                                model.removeAudio(url, fromField: index)
                            }
                        )
                        .disabled(model.isSaving || recorder.isRecording || recorder.isStarting)
                    }
                }
                #endif
            }
        }
        .amgiScreenBackground()
        .disabled(model.isSaving || model.isLoadingFields)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    // Seed the model directly: AddNoteContent has no `.task`, so the sample
    // fields aren't overwritten by a load and no live backend is touched.
    let model = AddNoteModel()
    model.decks = [.sample, .filtered]
    model.selectedDeckId = DeckInfo.sample.id
    model.notetypeNames = [.init(id: NotetypeID(1), name: "Basic"), .init(id: NotetypeID(2), name: "Cloze")]
    model.selectedNotetypeId = NotetypeID(1)
    model.fieldNames = ["Front", "Back"]
    model.draft = NoteDraft(fields: ["안녕하세요", "Hello"], tags: "vocab korean")
    return NavigationStack {
        AddNoteContent(model: model)
            .navigationTitle("Add Note")
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
