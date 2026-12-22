//
//  CardTopicBar.swift
//  ReviewFeature
//

import AnkiKit
import AppShared
import ReviewCore
import SwiftUI
import Theme
import UIKit

/// The question banks a card was made from, and once the answer is out, its
/// medical system: before that the system could give the answer away.
struct CardTopicBar: View {
    let topic: CardTopic
    let showsSystem: Bool

    @Environment(\.palette) private var palette
    @State private var opened: QuestionBank.Source?

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            ForEach(topic.sources) { source in
                Button { opened = source } label: {
                    CardTopicTag(title: source.bank.rawValue, symbol: "questionmark.circle.fill", color: palette.info)
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.plain)
                .popover(item: Binding(
                    get: { opened?.bank == source.bank ? opened : nil },
                    set: { opened = $0 }
                )) { source in
                    SourceQuestions(source: source).presentationCompactAdaptation(.popover)
                }
                .accessibilityHint(L("Shows the question numbers"))
            }
            Spacer(minLength: 0)
            if let system = topic.systems.first {
                HStack(spacing: AmgiSpacing.xs) {
                    CardTopicTag(title: system.title, symbol: system.symbol, color: palette.cardStateMature)
                        .labelStyle(.titleAndIcon)
                    // A card can serve more than one organ system.
                    ForEach(topic.systems.dropFirst().filter { $0.kind == .organ }.prefix(2)) { system in
                        CardTopicTag(title: system.title, symbol: system.symbol, color: palette.cardStateMature)
                            .labelStyle(.iconOnly)
                    }
                }
                .opacity(showsSystem ? 1 : 0)
                .accessibilityHidden(!showsSystem)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, AmgiSpacing.xs)
        .animation(AmgiMotion.quick, value: showsSystem)
        .onChange(of: topic) { opened = nil }
    }
}

private struct CardTopicTag: View {
    let title: String
    let symbol: String
    let color: Color

    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        let color = chromeForeground ?? color
        Label(title, systemImage: symbol)
            .amgiFont(.captionBold)
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, AmgiSpacing.sm)
            .padding(.vertical, AmgiSpacing.xs)
            .background(color.opacity(0.14), in: Capsule())
            .contentShape(Rectangle())
    }
}

private struct SourceQuestions: View {
    let source: QuestionBank.Source

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            Text(source.bank.rawValue).amgiFont(.bodyEmphasis)
            if source.questions.isEmpty {
                Text("The tags name no question number.", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), alignment: .leading)], spacing: AmgiSpacing.sm) {
                        ForEach(source.questions, id: \.self) { question in
                            Text(question).monospacedDigit().textSelection(.enabled)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 240)
                Button(L("Copy"), systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = source.questions.joined(separator: ", ")
                }
                .amgiFont(.captionBold)
            }
        }
        .amgiFont(.body)
        .padding()
        .frame(width: 280, alignment: .leading)
    }
}
