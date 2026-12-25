//
//  DeckFinishCard.swift
//  UI
//

public import Foundation
public import SwiftUI
import Theme

/// How long it takes until every card of a deck was learned.
public struct DeckFinishCardData: Equatable, Sendable {
    public let newCards: Int
    /// New, but suspended, so they never come up and are not counted.
    public let suspended: Int
    /// Reviews on the way included.
    public let minutes: Int
    /// Where that will likely end up.
    public let likely: ClosedRange<Int>
    /// Whether the user's own pace is known well.
    public let isSettled: Bool
    /// The days of study a week that all this is for.
    public let daysAWeek: Int
    /// When the last new card comes, and the time on each day of study. Nil when
    /// the deck gives no new cards.
    public let day: Date?
    public let minutesPerDay: Int?
    /// Whether so many reviews wait that no new cards come today.
    public let isHeldUp: Bool

    public init(
        newCards: Int, suspended: Int, minutes: Int, likely: ClosedRange<Int>, isSettled: Bool, daysAWeek: Int,
        day: Date?, minutesPerDay: Int?, isHeldUp: Bool = false
    ) {
        self.newCards = newCards
        self.suspended = suspended
        self.minutes = minutes
        self.likely = likely
        self.isSettled = isSettled
        self.daysAWeek = daysAWeek
        self.day = day
        self.minutesPerDay = minutesPerDay
        self.isHeldUp = isHeldUp
    }
}

struct DeckFinishCard: View {
    let data: DeckFinishCardData
    let onDaysAWeek: (Int) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InsightRow(label: L("Study time"), value: StudyTimeLabel.text(rounded: data.minutes), tone: palette.accent, isFirst: true)
            InsightRow(
                label: L("Likely"),
                value: L("\(StudyTimeLabel.time(rounded: data.likely.lowerBound)) to \(StudyTimeLabel.time(rounded: data.likely.upperBound))"),
                tone: nil, isFirst: false
            )
            daysAWeekRow
            if let day = data.day {
                InsightRow(label: L("Done by"), value: day.formatted(date: .abbreviated, time: .omitted), tone: nil, isFirst: false)
            }
            if let minutes = data.minutesPerDay {
                InsightRow(label: L("Time per study day"), value: StudyTimeLabel.text(rounded: minutes), tone: nil, isFirst: false)
            }
            InsightRow(label: L("New cards left"), value: data.newCards.formatted(), tone: nil, isFirst: false)
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text("All study until your last new card, reviews included. It is counted from your own cards, answers and speed, without pauses, and every study day makes it more yours.", bundle: .module)
                if !data.isSettled {
                    Text("Ranvier is still learning your pace. In the first week of study, or after a long break, this changes the most.", bundle: .module)
                }
                if data.day == nil { Text("This deck gives you no new cards. You can raise the limit in the deck options.", bundle: .module) }
                if data.isHeldUp { Text("The waiting reviews fill today's limit, so no new cards come. Until you catch up, the day moves back.", bundle: .module) }
                if data.suspended > 0 { Text("Suspended new cards, not counted: \(data.suspended)", bundle: .module) }
            }
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, AmgiSpacing.md)
        }
        .amgiCardChrome(fill: palette.surfaceElevated, edge: palette.separator, cornerRadius: AmgiRadius.inset)
    }

    private var daysAWeekRow: some View {
        HStack {
            Text("Study days a week", bundle: .module)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Picker(L("Study days a week"), selection: Binding(get: { data.daysAWeek }, set: onDaysAWeek)) {
                ForEach(1...7, id: \.self) { Text($0.formatted()).tag($0) }
            }
            .labelsHidden()
            .tint(palette.accent)
        }
        .amgiFont(.body)
        .frame(minHeight: 44)
        .padding(.leading, 16)
        // The menu has its own space around the number.
        .padding(.trailing, 4)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.border).frame(height: 0.5).padding(.leading, 16)
        }
    }
}

#if DEBUG
extension DeckFinishCardData {
    static let sample = Self(
        newCards: 1240, suspended: 3200, minutes: 3100, likely: 2170...4030, isSettled: true, daysAWeek: 5,
        day: Date(timeIntervalSinceNow: 41 * 86_400), minutesPerDay: 75
    )
}

#Preview {
    VStack {
        DeckFinishCard(data: .sample) { _ in }
        DeckFinishCard(
            data: .init(
                newCards: 90, suspended: 0, minutes: 144, likely: 100...187, isSettled: false, daysAWeek: 7, day: nil,
                minutesPerDay: nil
            )
        ) { _ in }
    }
    .padding()
    .environment(\.palette, .vividLight)
}
#endif
