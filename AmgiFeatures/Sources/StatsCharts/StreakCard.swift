//
//  StreakCard.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 18.09.2026.
//

public import Foundation
public import SwiftUI
import Theme
import UI

/// One day of the streak.
public struct StreakDay: Equatable, Sendable {
    public enum State: Equatable, Sendable { case studied, frozen, missed }

    /// 0 is today, -1 yesterday.
    public let offset: Int
    public let state: State
    let date: Date

    /// - Parameter today: a moment of the day that offset 0 stands for.
    public init(offset: Int, today: Date = .now, state: State) {
        date = Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today
        self.offset = offset
        self.state = state
    }
}

public struct StreakCard: View {
    private let streak: Int
    private let comparison: Int?
    private let week: [StreakDay]

    /// - Parameter week: the last days, today last. Empty hides them.
    public init(streak: Int, comparison: Int?, week: [StreakDay] = []) {
        self.week = week
        self.streak = streak
        self.comparison = comparison
    }

    @Environment(\.palette) private var palette

    public var body: some View {
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                HStack(spacing: AmgiSpacing.lg) {
                    AmgiIconView(.flame, size: 52, relativeTo: .largeTitle)
                        .saturation(streak > 0 ? 1 : 0)
                        .opacity(streak > 0 ? 1 : 0.5)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(streakLabel)
                            .amgiFont(.displayHero)
                            .foregroundStyle(palette.textPrimary)
                        if let comparisonLabel {
                            Text(comparisonLabel)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("Review streak"))
                .accessibilityValue(accessibilityValue)
                if !week.isEmpty {
                    HStack(spacing: AmgiSpacing.xs) {
                        ForEach(week, id: \.offset) { day($0) }
                    }
                    if week.contains(where: { $0.state == .frozen }) {
                        Text("A freeze saved your streak. You get one a week.", bundle: .module)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }
        }
    }

    private func day(_ day: StreakDay) -> some View {
        VStack(spacing: AmgiSpacing.xs) {
            ZStack {
                Circle().fill(day.state == .studied ? palette.fill(.warning) : palette.separator)
                switch day.state {
                case .studied:
                    Image(systemName: "checkmark")
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.label(on: palette.fill(.warning)))
                case .frozen:
                    AmgiIconView(.freeze, size: 22).dynamicTypeSize(.large)
                case .missed:
                    EmptyView()
                }
            }
            .frame(width: 32, height: 32)
            .overlay {
                if day.offset == 0 { Circle().stroke(palette.fill(.accent), lineWidth: 2).padding(-3) }
            }
            Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                .amgiFont(.micro)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ChartSpeech.day(day.offset))
        .accessibilityValue(Self.spoken(day.state))
    }

    private static func spoken(_ state: StreakDay.State) -> String {
        switch state {
        case .studied: L("Studied")
        case .frozen: L("Saved by a freeze")
        case .missed: L("Not studied")
        }
    }

    private var streakLabel: String {
        switch streak {
        case 0: L("No streak")
        case 1: L("1 day")
        default: L("\(streak) days")
        }
    }

    private var comparisonLabel: String? {
        guard let comparison else { return nil }
        guard streak > 0 || comparison != 0 else {
            return L("Review today to start one")
        }
        return switch comparison {
        case 1: L("1 day ahead of last month")
        case let n where n > 1: L("\(n) days ahead of last month")
        case -1: L("1 day behind last month")
        case let n where n < -1: L("\(-n) days behind last month")
        default: L("Level with last month")
        }
    }

    private var accessibilityValue: String {
        guard let comparisonLabel else { return streakLabel }
        return "\(streakLabel), \(comparisonLabel)"
    }
}

// MARK: - Preview

#if DEBUG
#Preview("Ahead") {
    StreakCard(streak: 36, comparison: 4, week: (-6...0).map {
        StreakDay(offset: $0, state: $0 == -3 ? .frozen : $0 == 0 ? .missed : .studied)
    }).padding()
}

#Preview("Behind") {
    StreakCard(streak: 2, comparison: -7).padding()
}

#Preview("No streak") {
    StreakCard(streak: 0, comparison: 0).padding()
}

#Preview("Loading comparison") {
    StreakCard(streak: 12, comparison: nil).padding()
}
#endif
