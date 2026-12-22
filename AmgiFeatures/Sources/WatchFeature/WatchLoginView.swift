//
//  WatchLoginView.swift
//  WatchFeature
//
//  Created by Leaf Eriksen on 17.07.2026.
//

import AnkiClients
import Dependencies
import os
public import SwiftUI
import Theme

private let logger = Logger(subsystem: "com.amgiapp.AmgiApp", category: "WatchLogin")

public struct WatchLoginView: View {
    @Dependency(\.syncClient) private var syncClient
    @State private var username = ""
    @State private var password = ""
    @State private var endpoint = ""
    @State private var notice: String?
    /// Form submission state. `showLoginFields` used to sit here too and was
    /// never read.
    enum SubmissionState {
        case idle
        case submitting
        case failed(String)
    }

    @State private var submission: SubmissionState = .idle
    var onLoginSuccess: () -> Void

    public init(onLoginSuccess: @escaping () -> Void) {
        self.onLoginSuccess = onLoginSuccess
    }

    private var isSubmitting: Bool {
        if case .submitting = submission { return true }
        return false
    }
    public var body: some View {
        ScrollView {
            loginFieldsView
        }
        .onAppear {
            let account = syncClient.account()
            endpoint = account.server ?? endpoint
            notice = account.notice
        }
    }
    private var loginFieldsView: some View {
        VStack {
            if let notice {
                Text(notice).font(.caption2)
            }
            TextField(L("Server URL"), text: $endpoint)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            TextField(L("Username"), text: $username)
                .textContentType(.username)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            SecureField(L("Password"), text: $password)
                .textContentType(.password)
            if case .failed(let error) = submission {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            Button {
                Task { await login() }
            } label: {
                if isSubmitting {
                    ProgressView()
                } else {
                    Text("Sign In", bundle: .module)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || username.isEmpty || password.isEmpty || isSubmitting)
        }
    }
    private func login() async {
        submission = .submitting
        do {
            try await SyncClient.login(server: endpoint, username: username, password: password)
            submission = .idle
            onLoginSuccess()
        } catch {
            logger.error("Login failed: \(error)")
            submission = .failed(error.localizedDescription)
        }
    }
}
