//
//  CardInfoModel.swift
//  AppShared
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Observation

@Observable
@MainActor
final class CardInfoModel {
    enum State: Equatable {
        case loading
        case loaded(CardInfo)
        case failed(String)
    }

    private(set) var state = State.loading
    /// What RWKV knows about the card. Nil while FSRS does its work.
    private(set) var rwkv: RwkvCard?
    /// Changing it needs a `load()`.
    var cardId: CardID
    /// All cards of the note, in the order of its templates.
    private(set) var cards: [CardID] = []

    @ObservationIgnored @Dependency(\.statsClient) private var stats
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient

    init(cardId: CardID) {
        self.cardId = cardId
    }

    func load() async {
        let id = cardId
        let rwkv = await stats.rwkvCard(id)
        let result: State
        do {
            let info = try await stats.cardInfo(id)
            if cards.isEmpty { cards = (try? await cardClient.idsOfNotes([info.note])) ?? [] }
            result = .loaded(info)
        } catch {
            result = .failed(error.localizedDescription)
        }
        // Another card of the note was picked meanwhile.
        guard id == cardId else { return }
        state = result
        self.rwkv = rwkv
    }
}
