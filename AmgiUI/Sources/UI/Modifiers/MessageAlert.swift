//
//  MessageAlert.swift
//  UI
//

public import SwiftUI
import Theme

extension View {
    /// Shows `message` with one OK button while there is one, and clears it
    /// when the alert goes away.
    public func messageAlert(_ title: String, message: Binding<String?>) -> some View {
        alert(
            title,
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
            ),
            presenting: message.wrappedValue
        ) { _ in
            Button(L("OK"), role: .cancel) {}
        } message: { Text($0) }
    }
}
