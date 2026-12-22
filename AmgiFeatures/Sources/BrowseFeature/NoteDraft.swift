//
//  NoteDraft.swift
//  BrowseFeature
//

import SwiftUI
import Theme
import UI

/// A note while it is typed: one text for each field, and the tags.
struct NoteDraft: Equatable {
    var fields: [String] = []
    var tags = ""

    var tagList: [String] { tags.split(separator: " ").map(String.init) }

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

        Section(L("Tags")) {
            TextField(L("Tags (space-separated)"), text: $draft.tags)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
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
