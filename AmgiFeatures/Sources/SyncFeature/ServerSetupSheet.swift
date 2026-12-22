//
//  ServerSetupSheet.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import AnkiClients
import Dependencies
import SwiftUI
import Theme
import UI

/// The one form that sets up sync: with a Mac, or with a server address and a
/// sign-in. Nothing is stored until the other side accepts.
struct ServerSetupSheet: View {
    @Binding var isPresented: Bool
    let onConnected: () -> Void

    @State private var server: String
    @State private var username: String
    @State private var password = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?

    init(isPresented: Binding<Bool>, onConnected: @escaping () -> Void) {
        @Dependency(\.syncClient) var syncClient
        let account = syncClient.account()
        _isPresented = isPresented
        self.onConnected = onConnected
        _server = State(initialValue: account.server ?? "")
        _username = State(initialValue: account.username ?? "")
    }

    private var canConnect: Bool {
        !isConnecting && !password.isEmpty
            && ![server, username].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                MacSetupSection {
                    isPresented = false
                    onConnected()
                }

                Section {
                    TextField(L("Server address"), text: $server)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .submitLabel(.next)
                    TextField(L("Username"), text: $username)
                        .textContentType(.username)
                        .submitLabel(.next)
                    SecureField(L("Password"), text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .onSubmit { if canConnect { isConnecting = true } }
                } header: {
                    Text("Sync Server", bundle: .module)
                } footer: {
                    Text("Use the address, username and password you set on your own Anki sync server.", bundle: .module)
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .disabled(isConnecting)

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .amgiStatusText(.danger, font: .caption)
                    }
                }

                Section {
                    Button { isConnecting = true } label: {
                        if isConnecting {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text("Connect", bundle: .module).frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(!canConnect)
                }
            }
            .amgiScreenBackground()
            .navigationTitle(L("Set Up Sync"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { isPresented = false }
                }
            }
            .task(id: isConnecting) { if isConnecting { await connect() } }
        }
        .sensoryFeedback(.error, trigger: errorMessage) { _, new in new != nil }
    }
}

private extension ServerSetupSheet {
    func connect() async {
        errorMessage = nil
        do {
            try await SyncClient.login(
                server: server,
                username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            isPresented = false
            onConnected()
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
        isConnecting = false
    }
}

#if DEBUG
#Preview {
    ServerSetupSheet(isPresented: .constant(true), onConnected: {})
}
#endif
