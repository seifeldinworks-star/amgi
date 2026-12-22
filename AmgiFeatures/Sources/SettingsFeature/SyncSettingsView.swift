//
//  SyncSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import SwiftUI
import Theme
import AppCore
import AnkiSync
import Dependencies
import SyncFeature

struct SyncSettingsView: View {
    @Dependency(\.syncCoordinator) private var coordinator
    @State private var mac: String?
    @State private var endpoint: String?
    @State private var username: String?
    @State private var isLoggedIn = false
    @State private var showServerSetup = false
    @State private var showDisableConfirm = false
    @State private var showLogoutConfirm = false

    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            if let mac {
                macSections(mac)
            } else if let endpoint {
                configuredSections(endpoint: endpoint)
            } else {
                disabledSection
            }
        }
        .navigationTitle(L("Sync"))
        .navigationBarTitleDisplayMode(.inline)
        .serverSetupSheet(isPresented: $showServerSetup) {
            refreshAccount()
            Task { await coordinator.startOrSetUp() }
        }
        .onAppear(perform: refreshAccount)
        .confirmationDialog(
            L("Disable Sync?"),
            isPresented: $showDisableConfirm,
            titleVisibility: .visible
        ) {
            Button(L("Disable"), role: .destructive) { signOut(forgettingServer: true) }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("Removes the server, credentials, and switches the app to local-only mode.", bundle: .module)
        }
    }

    // MARK: - Mac

    @ViewBuilder
    private func macSections(_ mac: String) -> some View {
        SettingsGroup {
            SettingsValueRow(title: L("Mac"), value: mac, systemImage: "desktopcomputer")
            SettingsSeparator()
            SettingsButtonRow(title: L("Change…"), systemImage: "arrow.triangle.2.circlepath") {
                showServerSetup = true
            }
            SettingsSeparator()
            SettingsButtonRow(title: L("Disconnect"), systemImage: "iphone.slash", isDestructive: true) {
                signOut(forgettingServer: false)
            }
        }
        .padding(.top, AmgiSpacing.lg)
        SettingsFootnote(L("Syncs your cards, progress, images and sounds with Anki on this Mac. Disconnecting deletes nothing."))
    }

    // MARK: - Configured

    @ViewBuilder
    private func configuredSections(endpoint: String) -> some View {
        SettingsSectionHeader(title: L("Server"))
        SettingsGroup {
            SettingsValueRow(
                title: "URL",
                value: endpoint,
                systemImage: "link",
                truncation: .middle
            )
        }

        SettingsSectionHeader(title: L("Account"))
        SettingsGroup {
            if isLoggedIn {
                if let username, !username.isEmpty {
                    SettingsValueRow(
                        title: L("Username"),
                        value: username,
                        systemImage: "person.crop.circle"
                    )
                    SettingsSeparator()
                }
                SettingsValueRow(
                    title: L("Credentials"),
                    value: L("Stored"),
                    systemImage: "key"
                )
            } else {
                SettingsButtonRow(
                    title: L("Sign In"),
                    systemImage: "person.crop.circle"
                ) {
                    showServerSetup = true
                }
            }
        }

        SettingsSectionHeader(title: L("Actions"))
        SettingsGroup {
            SettingsButtonRow(
                title: L("Change Server…"),
                systemImage: "arrow.triangle.2.circlepath"
            ) {
                showServerSetup = true
            }
            if isLoggedIn {
                SettingsSeparator()
                SettingsButtonRow(
                    title: L("Log Out…"),
                    systemImage: "rectangle.portrait.and.arrow.right",
                    isDestructive: true
                ) {
                    showLogoutConfirm = true
                }
                .confirmationDialog(
                    L("Log out?"),
                    isPresented: $showLogoutConfirm,
                    titleVisibility: .visible
                ) {
                    Button(L("Log Out"), role: .destructive) { signOut(forgettingServer: false) }
                    Button(L("Cancel"), role: .cancel) {}
                } message: {
                    Text("Removes the stored credentials for this server. Your local collection is unaffected; you can sign in again at any time.", bundle: .module)
                }
            }
        }

        SettingsGroup {
            SettingsButtonRow(
                title: L("Disable Sync (Local Only)…"),
                systemImage: "iphone.slash",
                isDestructive: true
            ) {
                showDisableConfirm = true
            }
        }
        .padding(.top, AmgiSpacing.lg)
        SettingsFootnote(L("Stops syncing. Your local collection is unaffected."))
    }

    // MARK: - Not configured

    @ViewBuilder
    private var disabledSection: some View {
        SettingsGroup {
            SettingsValueRow(
                title: L("Sync"),
                value: L("Disabled"),
                systemImage: "iphone"
            )
            SettingsSeparator()
            SettingsButtonRow(
                title: L("Set Up Sync…"),
                systemImage: "arrow.triangle.2.circlepath"
            ) {
                showServerSetup = true
            }
        }
        .padding(.top, AmgiSpacing.lg)
        SettingsFootnote(KeychainHelper.migrationNotice ?? L("Anki Premium works offline. You can sync with Anki on your Mac or with a sync server."))
    }
}

private extension SyncSettingsView {
    func refreshAccount() {
        mac = KeychainHelper.loadMac()?.name
        endpoint = KeychainHelper.loadEndpoint()
        username = KeychainHelper.loadUsername()
        isLoggedIn = KeychainHelper.loadHostKey()?.isEmpty == false
    }

    func signOut(forgettingServer: Bool) {
        coordinator.signOut(forgettingServer: forgettingServer)
        refreshAccount()
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { SyncSettingsView() }
}
#endif
