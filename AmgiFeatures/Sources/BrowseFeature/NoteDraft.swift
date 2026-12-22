//
//  NoteDraft.swift
//  BrowseFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// A note while it is typed: one text for each field, and the tags.
struct NoteDraft: Equatable {
    var fields: [String] = []
    var tags = ""

    var tagList: [String] { tags.split(separator: " ").map(String.init) }

    /// The tag of a medical system is there or not; the tags around it stay.
    func has(_ system: MedicalSystem, for track: MedicalTrack) -> Bool {
        tagList.contains(system.presetTag(for: track))
    }

    mutating func toggle(_ system: MedicalSystem, for track: MedicalTrack) {
        let tag = system.presetTag(for: track)
        tags = (has(system, for: track) ? tagList.filter { $0 != tag } : tagList + [tag]).joined(separator: " ")
    }

    /// Read as `$draft[fieldAt: index]`, which gives the field editors a
    /// stable binding. A note type that just changed can ask for a field that
    /// is not there yet.
    subscript(fieldAt index: Int) -> String {
        get { fields.indices.contains(index) ? fields[index] : "" }
        set { if fields.indices.contains(index) { fields[index] = newValue } }
    }
}

/// The part of the form that adding and editing a note share.
struct NoteDraftSections<RecordButton: View, Clips: View>: View {
    let fieldNames: [String]
    @Binding var draft: NoteDraft
    let errorMessage: String?
    @ViewBuilder let recordButton: (Int) -> RecordButton
    @ViewBuilder let clips: (Int) -> Clips

    @Environment(\.palette) private var palette

    var body: some View {
        Section(L("Fields")) {
            ForEach(Array(fieldNames.enumerated()), id: \.element) { index, name in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(name)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        recordButton(index)
                    }
                    RichNoteFieldEditor(htmlText: $draft[fieldAt: index])
                    clips(index)
                }
            }
        }

        Section {
            TextField(L("Tags (space-separated)"), text: $draft.tags)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            MedicalSystemPicker(draft: $draft)
        } header: {
            Text("Tags", bundle: .module)
        } footer: {
            Text("Choose a medical system for USMLE or general medicine, and the statistics count the note there.", bundle: .module)
        }

        if let errorMessage {
            Section {
                Text(errorMessage)
                    .amgiStatusText(.danger, font: .caption)
            }
        }
    }
}

extension NoteDraftSections where RecordButton == EmptyView, Clips == EmptyView {
    init(fieldNames: [String], draft: Binding<NoteDraft>, errorMessage: String?) {
        self.init(fieldNames: fieldNames, draft: draft, errorMessage: errorMessage) { _ in
            EmptyView()
        } clips: { _ in
            EmptyView()
        }
    }
}

/// Puts a note into a medical system with a ready-made tag, so the statistics
/// know where it belongs.
private struct MedicalSystemPicker: View {
    @Binding var draft: NoteDraft

    @Environment(\.palette) private var palette

    var body: some View {
        ForEach(MedicalTrack.allCases) { track in
            let chosen = MedicalSystem.allCases.filter { draft.has($0, for: track) }
            Menu {
                section(L("Systems"), .organ, track)
                section(L("Subjects"), .subject, track)
            } label: {
                LabeledContent {
                    HStack(spacing: AmgiSpacing.xs) {
                        Text(chosen.isEmpty ? L("None") : chosen.map(\.title).formatted(.list(type: .and)))
                            .multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.up.chevron.down").amgiFont(.micro).accessibilityHidden(true)
                    }
                    .foregroundStyle(chosen.isEmpty ? palette.textSecondary : palette.accent)
                } label: {
                    Text(track.title).foregroundStyle(palette.textPrimary)
                }
            }
            .menuActionDismissBehavior(.disabled)
        }
    }

    private func section(_ title: String, _ kind: MedicalSystem.Kind, _ track: MedicalTrack) -> some View {
        Section(title) {
            ForEach(MedicalSystem.allCases.filter { $0.kind == kind }) { system in
                Toggle(system.title, systemImage: system.symbol, isOn: Binding(
                    get: { draft.has(system, for: track) },
                    set: { _ in draft.toggle(system, for: track) }
                ))
            }
        }
    }
}
