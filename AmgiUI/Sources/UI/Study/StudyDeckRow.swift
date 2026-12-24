//
//  StudyDeckRow.swift
//  UI
//
//  Created by Vladimir Gusev on 15.05.2026.
//

public import SwiftUI
import Theme

/// A single deck in the Study "Up Next" list.
public struct StudyDeckRow: View {
    public let data: StudyDeckRowData
    public let onTap: () -> Void

    public init(data: StudyDeckRowData, onTap: @escaping () -> Void) {
        self.data = data
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            DeckCard(
                data: DeckRowViewData(
                    id: data.id,
                    name: data.name,
                    fullName: data.name,
                    newCount: data.newCount,
                    learnCount: data.learnCount,
                    reviewCount: data.reviewCount,
                    isFiltered: data.isFiltered,
                    subdeckCount: 0,
                    colorIndex: data.colorIndex
                ),
                parentPath: data.parentPath
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressScale)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Due row") {
    StudyDeckRow(
        data: StudyDeckRowData(
            id: 1,
            name: "한국어 · Vocab Typing",
            newCount: 10,
            learnCount: 8,
            reviewCount: 7,
            isFiltered: false
        ),
        onTap: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}

#Preview("Filtered deck") {
    StudyDeckRow(
        data: StudyDeckRowData(
            id: 2,
            name: "Hard cards only",
            newCount: 0,
            learnCount: 0,
            reviewCount: 24,
            isFiltered: true
        ),
        onTap: {}
    )
    .padding()
    .environment(\.palette, .vividLight)
}
#endif
