//
//  AboutView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import SwiftUI
import Theme

struct AboutView: View {
    private var appVersion: String {
        let bundle = Bundle.main
        let short = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return "\(short) (\(build))"
    }

    var body: some View {
        SettingsPage {
            SettingsSectionHeader(title: "Ranvier")
            SettingsGroup {
                SettingsValueRow(
                    title: L("Version"),
                    value: appVersion,
                    systemImage: "number"
                )
                SettingsSeparator()
                Link(destination: URL(string: "https://github.com/seifeldinworks-star/amgi")!) {
                    SettingsValueRow(
                        title: L("Source code"),
                        value: "seifeldinworks-star/amgi",
                        systemImage: "chevron.left.forwardslash.chevron.right"
                    )
                }
                .buttonStyle(.plain)
            }

            SettingsSectionHeader(title: L("Acknowledgements"))
            SettingsGroup {
                Link(destination: URL(string: "https://github.com/antigluten/amgi")!) {
                    SettingsValueRow(
                        title: L("Original app"),
                        value: "antigluten/amgi",
                        systemImage: "arrow.triangle.branch"
                    )
                }
                .buttonStyle(.plain)
                SettingsSeparator()
                SettingsValueRow(
                    title: L("Anki engine"),
                    value: "ankitects/anki",
                    systemImage: "shippingbox"
                )
                SettingsSeparator()
                Link(destination: URL(string: "https://github.com/JSchoreels/anki-rwkv")!) {
                    SettingsValueRow(
                        title: L("RWKV engine"),
                        value: "JSchoreels/anki-rwkv",
                        systemImage: "brain"
                    )
                }
                .buttonStyle(.plain)
                SettingsSeparator()
                Link(destination: URL(string: "https://github.com/BlinkDL/RWKV-LM")!) {
                    SettingsValueRow(
                        title: L("RWKV design"),
                        value: "BlinkDL/RWKV-LM",
                        systemImage: "point.3.connected.trianglepath.dotted"
                    )
                }
                .buttonStyle(.plain)
                SettingsSeparator()
                Link(destination: URL(string: "https://github.com/open-spaced-repetition")!) {
                    SettingsValueRow(
                        title: L("Memory research"),
                        value: "open-spaced-repetition",
                        systemImage: "chart.xyaxis.line"
                    )
                }
                .buttonStyle(.plain)
                SettingsSeparator()
                Link(destination: URL(string: "https://github.com/antigluten/amgi/blob/main/CONTRIBUTORS.md")!) {
                    SettingsValueRow(
                        title: L("Community"),
                        value: L("Contributors"),
                        systemImage: "person.2"
                    )
                }
                .buttonStyle(.plain)
            }
            SettingsFootnote(L("Ranvier is free software under AGPL-3.0, based on the original Amgi (github.com/antigluten/amgi). It uses the official Anki Rust backend, which remains the work of its authors."))
            SettingsFootnote(L("RWKV learned from the reviews of many Anki users. It is not part of the app: you download it yourself, for personal use and research only."))
            SettingsFootnote(L("Anki is a registered trademark of Anki Software LLC. Ranvier is not affiliated with or endorsed by Anki Software LLC."))
        }
        .navigationTitle(L("About"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { AboutView() }
}
#endif
