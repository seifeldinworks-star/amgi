//
//  TextPromptSheet.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 17.09.2026.
//

import SwiftUI
import Foundation
import Theme
import UI

/// Asks for one line of text, such as a name. `onConfirm` gets it without the
/// spaces around it, and returns why it failed, or nil to close the sheet.
struct TextPromptSheet: View {
    let title: String
    let placeholder: String
    let footer: String?
    let confirmLabel: String
    let errorTitle: String
    let keyboard: UIKeyboardType
    let capitalization: TextInputAutocapitalization
    let isValid: (String) -> Bool
    let onConfirm: (String) async -> String?

    @State private var text: String
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        placeholder: String,
        text: String = "",
        footer: String? = nil,
        confirmLabel: String,
        errorTitle: String,
        keyboard: UIKeyboardType = .default,
        capitalization: TextInputAutocapitalization = .sentences,
        isValid: @escaping (String) -> Bool = { !$0.isEmpty },
        onConfirm: @escaping (String) async -> String?
    ) {
        self.title = title
        self.placeholder = placeholder
        _text = State(initialValue: text)
        self.footer = footer
        self.confirmLabel = confirmLabel
        self.errorTitle = errorTitle
        self.keyboard = keyboard
        self.capitalization = capitalization
        self.isValid = isValid
        self.onConfirm = onConfirm
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(placeholder, text: $text)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(capitalization)
                        .keyboardType(keyboard)
                        .focused($isFocused)
                } footer: {
                    if let footer { Text(footer) }
                }
            }
            .amgiScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .messageAlert(errorTitle, message: $errorMessage)
            .onAppear { isFocused = true }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Cancel")) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(confirmLabel) { Task { await confirm() } }
                .disabled(!isValid(trimmed) || isWorking)
        }
    }

    private func confirm() async {
        isWorking = true
        defer { isWorking = false }
        errorMessage = await onConfirm(trimmed)
        if errorMessage == nil { dismiss() }
    }
}
