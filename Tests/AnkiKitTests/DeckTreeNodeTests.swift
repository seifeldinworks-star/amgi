//
//  DeckTreeNodeTests.swift
//  AnkiKitTests
//
//  Created by Vladimir Gusev on 07.05.2026.
//

import Testing
@testable import AnkiKit

@Suite struct DeckTreeNodeTests {
    private func makeNode(
        id: Int64,
        name: String,
        fullName: String? = nil,
        counts: DeckCounts = .zero,
        children: [DeckTreeNode] = []
    ) -> DeckTreeNode {
        DeckTreeNode(
            id: DeckID(id),
            name: name,
            fullName: fullName ?? name,
            counts: counts,
            children: children
        )
    }

    // MARK: - flattened

    @Test func flattened_skips_receiver_and_walks_descendants() {
        let leaf = makeNode(id: 200, name: "Vocab", fullName: "Korean::Vocab")
        let parent = makeNode(id: 100, name: "Korean", children: [leaf])

        let flat = parent.flattened()

        #expect(flat.count == 1)
        #expect(flat[0].id == DeckID(200))
        #expect(flat[0].name == "Korean::Vocab")
    }

    @Test func array_flattened_includes_all_top_level_nodes() {
        let a = makeNode(id: 1, name: "A", counts: DeckCounts(newCount: 1, learnCount: 0, reviewCount: 0))
        let b = makeNode(id: 2, name: "B", counts: DeckCounts(newCount: 0, learnCount: 2, reviewCount: 0))

        let flat: [DeckInfo] = [a, b].flattened()

        #expect(flat.map(\.id) == [DeckID(1), DeckID(2)])
        #expect(flat[0].counts.newCount == 1)
        #expect(flat[1].counts.learnCount == 2)
    }

    @Test func array_flattened_walks_nested_children() {
        let leaf = makeNode(id: 30, name: "Leaf", fullName: "Top::Leaf")
        let mid = makeNode(id: 20, name: "Mid", fullName: "Top::Mid", children: [leaf])
        let top = makeNode(id: 10, name: "Top", children: [mid])

        let flat: [DeckInfo] = [top].flattened()

        #expect(flat.map(\.name) == ["Top", "Top::Mid", "Top::Leaf"])
    }

    @Test func topLevelCounts_respects_parent_limits_and_keeps_nested_decks() {
        let leaf = makeNode(
            id: 3, name: "Vocab", fullName: "Korean::Study::Vocab",
            counts: DeckCounts(newCount: 20, learnCount: 2, reviewCount: 30)
        )
        let child = makeNode(
            id: 2, name: "Study", fullName: "Korean::Study",
            counts: DeckCounts(newCount: 10, learnCount: 2, reviewCount: 25), children: [leaf]
        )
        let parent = makeNode(
            id: 1, name: "Korean",
            counts: DeckCounts(newCount: 5, learnCount: 3, reviewCount: 15), children: [child]
        )
        let other = makeNode(
            id: 4, name: "French", counts: DeckCounts(newCount: 1, learnCount: 2, reviewCount: 3)
        )

        let decks = [parent, other].flattened()
        let counts = decks.topLevelCounts

        #expect(counts == DeckCounts(newCount: 6, learnCount: 5, reviewCount: 18))
        #expect(counts.total == 29)
        #expect(decks.map(\.counts) == [parent.counts, child.counts, leaf.counts, other.counts])
    }

    @Test func topLevelCounts_excludes_due_children_of_a_capped_out_parent() {
        let decks = [
            DeckInfo(id: DeckID(1), name: "Korean"),
            DeckInfo(
                id: DeckID(2), name: "Korean::Vocab",
                counts: DeckCounts(newCount: 10, learnCount: 0, reviewCount: 5)
            ),
        ]

        #expect(decks.topLevelCounts == .zero)
    }

    // MARK: - decksWithOwnCardsDue

    @Test func decksWithOwnCardsDue_lists_each_card_once() {
        func due(_ count: Int) -> DeckCounts { DeckCounts(newCount: 0, learnCount: 0, reviewCount: count) }
        let leafA = makeNode(id: 3, name: "MSK", fullName: "Top::Step 2::MSK", counts: due(20))
        let leafB = makeNode(id: 4, name: "Cardio", fullName: "Top::Step 2::Cardio", counts: due(5))
        let done = makeNode(id: 5, name: "Neuro", fullName: "Top::Step 2::Neuro")
        let mid = makeNode(id: 2, name: "Step 2", fullName: "Top::Step 2", counts: due(25), children: [leafA, leafB, done])
        let ownCards = makeNode(id: 1, name: "Top", counts: due(30), children: [mid])
        let limited = makeNode(
            id: 6, name: "Limited",
            children: [makeNode(id: 7, name: "Child", fullName: "Limited::Child", counts: due(9))]
        )

        let listed = [ownCards, limited].decksWithOwnCardsDue()

        #expect(listed.map(\.name) == ["Top", "Top::Step 2::MSK", "Top::Step 2::Cardio"])
    }

    // MARK: - sortedByName

    @Test func array_sortedByName_returns_DeckInfo_sorted() {
        let beta = makeNode(id: 1, name: "Beta")
        let alpha = makeNode(id: 2, name: "Alpha")

        let sorted = [beta, alpha].sortedByName

        #expect(sorted.map(\.name) == ["Alpha", "Beta"])
    }

    @Test func deckInfo_sortedByName_sorts_by_name() {
        let infos: [DeckInfo] = [
            DeckInfo(id: DeckID(1), name: "Zeta"),
            DeckInfo(id: DeckID(2), name: "Alpha"),
        ]

        #expect(infos.sortedByName.map(\.name) == ["Alpha", "Zeta"])
    }

    // MARK: - find

    @Test func find_returns_matching_descendant() {
        let leaf = makeNode(id: 200, name: "Vocab", fullName: "Korean::Vocab")
        let parent = makeNode(id: 100, name: "Korean", children: [leaf])

        let hit = parent.find(DeckID(200))

        #expect(hit?.id == DeckID(200))
    }

    @Test func find_returns_nil_when_absent() {
        let parent = makeNode(id: 100, name: "Korean")
        #expect(parent.find(DeckID(999)) == nil)
    }

    @Test func array_find_searches_across_top_level_nodes() {
        let a = makeNode(id: 1, name: "A")
        let b = makeNode(id: 2, name: "B")
        #expect([a, b].find(DeckID(2))?.id == DeckID(2))
        #expect([a, b].find(DeckID(3)) == nil)
    }

    // MARK: - colorIndex

    @Test func a_deck_keeps_its_colour_when_decks_are_sorted_or_added() {
        let leaf = makeNode(id: 300, name: "Vocab", fullName: "Korean::Vocab")
        let korean = makeNode(id: 20, name: "Korean", children: [leaf])
        let cardio = makeNode(id: 10, name: "Cardio")
        let newer = makeNode(id: 30, name: "Anatomy")

        #expect([cardio, korean].colorIndex(of: korean.id) == 1)
        #expect([newer, korean, cardio].colorIndex(of: korean.id) == 1)
        #expect([newer, korean, cardio].colorIndex(of: leaf.id) == 1, "a subdeck wears its parent's colour")
        #expect([newer, korean, cardio].colorIndex(of: newer.id) == 2)
    }
}
