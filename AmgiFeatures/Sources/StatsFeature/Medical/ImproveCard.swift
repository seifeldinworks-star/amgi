//
//  ImproveCard.swift
//  StatsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// The first things to work on, on the way to the rest of them.
struct ImproveCard: View {
    /// Nil until the cards are sorted.
    let report: StudyReport?
    let onOpen: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onOpen) {
            AmgiCard(cornerRadius: AmgiRadius.inset) {
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    HStack(spacing: AmgiSpacing.sm) {
                        AmgiIconView(.target)
                        Text("What to Improve", bundle: .module)
                            .amgiFont(.bodyEmphasis)
                            .foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 0)
                        if report == nil { ProgressView() } else { Chevron() }
                    }
                    if let report { lines(report) }
                }
            }
        }
        .buttonStyle(.pressScale)
        .accessibilityHint(L("Opens the medical systems"))
    }

    @ViewBuilder
    private func lines(_ report: StudyReport) -> some View {
        let systems = report.weakestSystems.prefix(2)
        let topic = report.weakestTopics(limit: 1).first
        let fading = report.fading(name: "").tally.cards
        ForEach(systems, id: \.system) { system, group in
            line(system.title, symbol: system.symbol, color: system.color(in: palette), value: group.tally.retention)
        }
        if let topic {
            line(topic.name, symbol: "scope", color: palette.danger, value: topic.tally.retention)
        }
        if fading > 0 {
            line(L("\(fading) learned cards are fading"), symbol: "hourglass", color: palette.warning)
        }
        if systems.isEmpty, topic == nil, fading == 0 {
            Text("Cards and questions by system", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func line(_ title: String, symbol: String, color: Color, value: Double? = nil) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(palette.textPrimary).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let value { PercentLabel(value: value, scale: .cards) }
        }
        .amgiFont(.body)
    }
}
