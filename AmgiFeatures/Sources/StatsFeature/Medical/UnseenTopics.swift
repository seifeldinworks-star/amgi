//
//  UnseenTopics.swift
//  StatsFeature
//

import AnkiKit
import AppCore
import AppShared
import Sharing
import SwiftUI
import Theme
import UI

/// The topics with the most high-yield cards the user has never seen, as tiles
/// that are larger the more cards wait in them.
struct UnseenTopics: View {
    let report: StudyReport
    let model: MedicalStatsModel
    /// The system whose page the topics are on. Its picture is not repeated.
    var place: MedicalSystem?

    @Shared(.highYieldExam) private var exam
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Decks without the AnKing tags have nothing to say here.
        if StepExam.allCases.contains(where: { report.all.tally.highYield(for: $0).cards > 0 }) {
            let topics = report.unseenHighYield(for: exam, in: place, limit: 5)
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                StatsHeading(L("High Yield, Not Seen Yet"), source: source)
                Picker(L("Exam"), selection: Binding($exam)) {
                    Text(verbatim: "Step 1").tag(StepExam.step1)
                    Text(verbatim: "Step 2").tag(StepExam.step2)
                    Text(verbatim: "Step 3").tag(StepExam.step3)
                }
                .pickerStyle(.segmented)
                Text(report.highYieldCaption(for: exam, in: place, isEmpty: topics.isEmpty))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                MosaicLayout(
                    weights: topics.map { Double($0.tally.highYield(for: exam).unseen) },
                    isSingleColumn: typeSize.isAccessibilitySize
                ) {
                    ForEach(topics) { topic in
                        NavigationLink {
                            StudyGroupView(group: topic, report: report, model: model)
                        } label: {
                            UnseenTile(
                                topic: topic, count: topic.tally.highYield(for: exam).unseen, place: place,
                                isLargest: topic == topics.first
                            )
                        }
                        .buttonStyle(.pressScale)
                    }
                }
            }
        }
    }

    private var source: [String] {
        [
            L("Step 1: Meynert does not decide what is high yield. Members of the AnKing team rated cards from 1 to 5 by how much you need them to answer practice questions. Meynert counts their levels 1 and 2."),
            L("Step 2 and Step 3: AnKing did not rate cards for these exams. Meynert lists the ones that AnKing tags with NBME practice exams: the forms of each step, the subject forms (CMS) for Step 2 and the CCS cases of UWorld for Step 3."),
            L("None of this is a statistic of the real exam. A card that is not listed, or that has a low rating, can still come up."),
            L("In your copy of the deck, \(report.digest.ratedNotes) of \(report.digest.step1Notes) Step 1 notes have a rating. Ratings and exam tags change when the AnKing deck is updated, so an old copy shows an old list."),
            L("The topics are listed by how many of these cards you have never answered. A larger tile means more cards, not a more important topic."),
        ]
    }
}

extension StudyReport {
    /// Says which cards the topics come from, or why there are none.
    func highYieldCaption(for exam: StepExam, in place: MedicalSystem?, isEmpty: Bool) -> String {
        let cards = all.tally.highYield(for: exam).cards
        if cards == 0 {
            return exam == .step1
                ? L("Your copy of the AnKing deck has no high-yield ratings. A newer copy has them.")
                : L("Your copy of the AnKing deck has no tags for the practice exams of this step. A newer copy has them.")
        }
        if isEmpty {
            // Counted by topic, like the tiles: a topic also has cards of other systems.
            let hasCards = topics.contains {
                $0.tally.highYield(for: exam).cards > 0 && (place.map($0.systems.contains) ?? true)
            }
            return hasCards
                ? L("You have started all of these cards here.") : L("AnKing marks no cards here for this step.")
        }
        return switch exam {
        case .step1: L("From \(cards) cards the AnKing team rated high yield. Larger tiles hold more you have not started.")
        case .step2: L("From \(cards) cards AnKing tags with NBME practice exams. Larger tiles hold more you have not started.")
        case .step3: L("From \(cards) cards AnKing tags with NBME practice exams and CCS cases. Larger tiles hold more you have not started.")
        }
    }
}

private struct UnseenTile: View {
    let topic: StudyGroup
    let count: Int
    let place: MedicalSystem?
    let isLargest: Bool

    @Environment(\.palette) private var palette

    var body: some View {
        let color = topic.color(in: palette, place: place)
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            HStack(alignment: .top) {
                Text(count, format: .number)
                    .amgiFont(isLargest ? .displayHero : .sectionHeading, .monospacedDigits)
                Spacer(minLength: 0)
                if topic.system(besides: place) != nil {
                    AmgiIconView(topic.icon(place: place), size: isLargest ? 48 : 36)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                }
            }
            Spacer(minLength: 0)
            Text(topic.name)
                .amgiFont(isLargest ? .bodyEmphasis : .captionBold)
                .multilineTextAlignment(.leading)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .amgiCardChrome(
            fill: palette.surface.mix(with: color, by: 0.16), edge: palette.surface.mix(with: color, by: 0.4),
            cornerRadius: AmgiRadius.inset
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(topic.spokenName(in: place))
        .accessibilityValue(L("\(count) cards to start"))
        .accessibilityAddTraits(.isButton)
    }
}

/// Tiles two to a row, the first one alone if their number is odd. Heavier
/// tiles are larger, but none gets too small for its text.
struct MosaicLayout: Layout {
    let weights: [Double]
    var isSingleColumn = false
    var spacing = AmgiSpacing.sm
    /// The height of the row that needs the most.
    var tallest: CGFloat = 144

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        return CGSize(width: width, height: frames(in: width, subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// The places of the tiles in each row.
    static func rows(_ count: Int, isSingleColumn: Bool) -> [Range<Int>] {
        guard !isSingleColumn else { return (0..<count).map { $0..<($0 + 1) } }
        let alone = count % 2
        return (alone == 1 ? [0..<1] : []) + stride(from: alone, to: count, by: 2).map { $0..<($0 + 2) }
    }

    /// How much of its row the first of two tiles takes.
    static func share(_ first: Double, _ second: Double) -> Double {
        first + second > 0 ? min(0.6, max(0.4, first / (first + second))) : 0.5
    }

    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let rows = Self.rows(subviews.count, isSingleColumn: isSingleColumn)
        let sums = rows.map { weights[$0].reduce(0, +) }
        let most = max(1, sums.max() ?? 1)
        var top: CGFloat = 0, frames: [CGRect] = []
        for (row, sum) in zip(rows, sums) {
            var widths = [width]
            if row.count == 2 {
                let first = (width - spacing) * Self.share(weights[row.lowerBound], weights[row.lowerBound + 1])
                widths = [first, width - spacing - first]
            }
            // The text always fits, whatever the weights say.
            let needed = zip(row, widths).map { subviews[$0].sizeThatFits(.init(width: $1, height: nil)).height }.max() ?? 0
            let height = max(needed, isSingleColumn ? 0 : tallest * sum / most)
            var left: CGFloat = 0
            for width in widths {
                frames.append(CGRect(x: left, y: top, width: width, height: height))
                left += width + spacing
            }
            top += height + spacing
        }
        return frames
    }
}
