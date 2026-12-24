//
//  LibraryShortcuts.swift
//  UI
//

#if !os(watchOS)
public import SwiftUI
import Theme

/// The exam in one line, for the Library.
public struct ExamBadgeData: Equatable, Hashable, Sendable {
    public let title: String
    public let caption: String
    /// Whether the daily limit is too low to see every card in time.
    public let isBehind: Bool

    public init(title: String, caption: String, isBehind: Bool) {
        self.title = title
        self.caption = caption
        self.isBehind = isBehind
    }
}

/// The ways to study that do not start from a deck.
struct LibraryShortcuts: View {
    let exam: ExamBadgeData?
    let onCustomStudy: () -> Void
    let onExam: () -> Void
    let onSolvedQuestions: () -> Void
    let onNextQuestions: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: AmgiSpacing.md)) : AnyLayout(HStackLayout(spacing: AmgiSpacing.md))
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            layout {
                shortcut(.bolt, L("Custom Study"), L("Leeches, cram or study ahead"), action: onCustomStudy)
                shortcut(
                    .exam, exam?.title ?? L("Exam Plan"), exam?.caption ?? L("How many new cards a day"),
                    isWarning: exam?.isBehind ?? false, action: onExam
                )
            }
            // Both as high as the higher one.
            .fixedSize(horizontal: false, vertical: true)
            Text("Question Banks", bundle: .module)
                .amgiFont(.sectionHeading)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            layout {
                shortcut(
                    .added, L("Add Questions"), L("Paste their numbers and add their cards"), action: onSolvedQuestions
                )
                shortcut(
                    .target, L("Next Questions"), L("The ones that test the cards you know"), action: onNextQuestions
                )
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func shortcut(
        _ icon: AmgiIcon, _ title: String, _ caption: String, isWarning: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            AmgiCard(
                cornerRadius: AmgiRadius.inset,
                contentInsets: EdgeInsets(
                    top: AmgiSpacing.md, leading: AmgiSpacing.md, bottom: AmgiSpacing.md, trailing: AmgiSpacing.sm
                )
            ) {
                HStack(spacing: AmgiSpacing.sm) {
                    AmgiIconView(icon, size: 32)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Text(caption).amgiFont(.caption)
                            .foregroundStyle(isWarning ? palette.warning : palette.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .buttonStyle(.pressScale)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
#endif
