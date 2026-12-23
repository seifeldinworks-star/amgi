//
//  NativeCardView.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 20.07.2026.
//

import SwiftUI
import UI
import Theme
import AmgiCardWeb

/// Native SwiftUI renderer for allowlist-simple cards (R11). Renders the
/// side's parsed blocks on an `AmgiCard` surface. The question's first line
/// leads the front; on the back, where Anki repeats the question above an
/// `<hr>`, the first line below it leads. A leading line gets smaller as it
/// gets longer, so a whole sentence does not fill the screen.
struct NativeCardView: View {
    let content: NativeCardContent
    let isAnswerSide: Bool
    let mediaFolder: URL?
    var textScale: Double = 1
    var alignment = CardWebViewContentAlignment.center
    var onImage: (URL) -> Void = { _ in }
    var onReplay: (() -> Void)?
    var gestures: Set<CardGesture> = []
    var bottomInset: CGFloat = 0
    var onGesture: (CardGesture) -> Void = { _ in }

    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            AmgiCard(
                background: .surface,
                cornerRadius: AmgiRadius.card,
                contentInsets: EdgeInsets(top: 32, leading: 20, bottom: 32, trailing: 20)
            ) {
                VStack(spacing: AmgiSpacing.lg) {
                    ForEach(Array(content.blocks.enumerated()), id: \.offset) { index, block in
                        blockView(block, isLeading: index == leadingIndex)
                    }
                    if let onReplay {
                        Button(action: onReplay) {
                            Image(systemName: "speaker.wave.2.fill")
                                .amgiFont(.cardTitle)
                                .padding(AmgiSpacing.md)
                        }
                        .buttonStyle(AmgiFilledButtonStyle(palette.fill(.info)))
                        .accessibilityLabel(L("Replay Audio"))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal)
            .padding(.vertical, AmgiSpacing.sm)
        }
        .defaultScrollAnchor(alignment == .center ? .center : .top, for: .alignment)
        .cardGestures(gestures, bottomInset: bottomInset, perform: onGesture)
    }

    private var leadingIndex: Int? {
        let start = isAnswerSide ? content.blocks.firstIndex(of: .divider) ?? 0 : 0
        return content.blocks[start...].firstIndex {
            if case .text = $0 { return true }
            return false
        }
    }

    static func leadingSize(characters: Int) -> CGFloat {
        switch characters {
        case ...20: 40
        case ...60: 30
        case ...140: 25
        default: 21
        }
    }

    @ViewBuilder
    private func blockView(_ block: NativeCardContent.Block, isLeading: Bool) -> some View {
        switch block {
        case .text(let attributed):
            Text(attributed)
                .amgiFont(
                    size: (isLeading ? Self.leadingSize(characters: attributed.characters.count) : 20) * textScale,
                    weight: isLeading ? .semibold : .regular
                )
                .minimumScaleFactor(isLeading ? 0.5 : 1)
                .multilineTextAlignment(.center)
                .foregroundStyle(palette.textPrimary)
        case .image(let filename):
            // Decoded and downsampled off the main thread — a full-resolution
            // decode here lands squarely in the answer-reveal frame.
            DownsampledImage(
                url: mediaFolder?.appendingPathComponent(filename),
                maxPixelSize: AmgiImagePixelSize.card
            ) { image in
                image
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous))
                    .onTapGesture {
                        if let url = mediaFolder?.appendingPathComponent(filename) { onImage(url) }
                    }
                    .accessibilityAddTraits(.isButton)
            } placeholder: {
                EmptyView()
            }
        case .divider:
            Rectangle()
                .fill(palette.separator)
                .frame(height: 1)
                .padding(.horizontal, 24)
        }
    }
}

#if DEBUG
#Preview("Front") {
    NativeCardView(
        content: .parse(html: "猫"),
        isAnswerSide: false,
        mediaFolder: nil
    )
}

#Preview("Back") {
    NativeCardView(
        content: .parse(html: "猫<hr>cat<br><i>The cat sat on the mat.</i>"),
        isAnswerSide: true,
        mediaFolder: nil
    )
}
#endif
