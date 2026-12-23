//
//  AutomaticBackupView.swift
//  SettingsFeature
//

import AnkiKit
import AppCore
import AppShared
import Sharing
import SwiftUI
import Theme
import UI

/// How often the app backs up the cards by itself, and how many it keeps.
struct AutomaticBackupView: View {
    let library: BackupLibrary

    @Shared(.automaticBackups) private var interval
    @Environment(\.palette) private var palette
    @State private var model = AutomaticBackupModel()
    @State private var backups: [BackupLibrary.Entry] = []

    var body: some View {
        SettingsPage {
            intervalSection
            if interval != .off, let limits = model.limits { limitsSection(limits) }
            statusSection
        }
        .navigationTitle(L("Automatic backups"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            backups = library.entries()
            await model.load()
        }
        .messageAlert(L("Backup problem"), message: $model.errorMessage)
    }

    private var intervalSection: some View {
        Group {
            SettingsSectionHeader(title: L("Schedule"))
            SettingsGroup {
                SettingsPickerRow(
                    title: L("How often"), systemImage: "clock.arrow.2.circlepath", selection: Binding($interval)
                ) {
                    ForEach(AutomaticBackupInterval.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            SettingsFootnote(L("Meynert saves your cards and reviews when you leave the app, if anything changed. Pictures and sounds are not included."))
        }
    }

    private func limitsSection(_ limits: BackupLimits) -> some View {
        Group {
            SettingsSectionHeader(title: L("Backups to keep"))
            SettingsGroup {
                limitRow(L("Daily"), systemImage: "sun.max", \.daily, of: limits)
                SettingsSeparator()
                limitRow(L("Weekly"), systemImage: "calendar", \.weekly, of: limits)
                SettingsSeparator()
                limitRow(L("Monthly"), systemImage: "calendar.badge.clock", \.monthly, of: limits)
            }
            SettingsFootnote(L("Everything from today and yesterday stays. Before that, Meynert keeps one backup per day, then per week, then per month, up to these numbers, and deletes the rest. Anki on your computer uses the same numbers."))
        }
    }

    private func limitRow(
        _ title: String, systemImage: String, _ limit: WritableKeyPath<BackupLimits, Int> & Sendable, of limits: BackupLimits
    ) -> some View {
        SettingsStepperRow(
            title: title,
            systemImage: systemImage,
            value: Binding { limits[keyPath: limit] } set: { model.set(limit, to: $0) },
            range: 0...max(99, limits[keyPath: limit]),
            step: 1,
            format: { $0.formatted() }
        )
    }

    private var statusSection: some View {
        Group {
            SettingsSectionHeader(title: L("On this device"))
            SettingsGroup {
                SettingsValueRow(
                    title: L("Last automatic backup"),
                    value: backups.first?.formattedDate ?? L("None yet"),
                    systemImage: "checkmark.circle",
                    isMuted: backups.isEmpty
                )
                SettingsSeparator()
                SettingsValueRow(
                    title: L("Space used"), value: BackupLibrary.totalSize(of: backups), systemImage: "internaldrive"
                )
            }
            if let failure = AutomaticBackup.shared.failure {
                Text("The last automatic backup failed: \(failure)", bundle: .module)
                    .amgiStatusText(.danger, font: .caption)
                    .padding(.horizontal, AmgiSpacing.xxl)
                    .padding(.top, AmgiSpacing.sm)
            }
        }
    }
}

extension AutomaticBackupInterval {
    var title: String {
        switch self {
        case .off: L("Off")
        case .hourly: L("Every hour")
        case .sixHourly: L("Every 6 hours")
        case .daily: L("Once a day")
        case .weekly: L("Once a week")
        }
    }
}

#if DEBUG

#Preview {
    NavigationStack { AutomaticBackupView(library: .automatic(profileName: "Preview")) }
}
#endif
