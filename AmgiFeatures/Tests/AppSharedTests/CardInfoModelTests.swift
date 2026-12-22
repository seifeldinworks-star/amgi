import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Testing
@testable import AppShared

@MainActor
@Suite struct CardInfoModelTests {
    private struct Gone: LocalizedError {
        var errorDescription: String? { "No such card" }
    }

    private nonisolated static func info(of card: CardID) -> CardInfo {
        CardInfo(
            note: NoteID(7), deck: "Default", notetype: "Cloze", template: "Cloze \(card.rawValue)",
            preset: "Default", added: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func everyCardOfTheNoteCanBeLookedAt() async {
        await withDependencies {
            $0.statsClient.cardInfo = { Self.info(of: $0) }
            $0.cardClient.idsOfNotes = { notes in
                #expect(notes == [NoteID(7)])
                return [CardID(1), CardID(2)]
            }
        } operation: {
            let model = CardInfoModel(cardId: CardID(2))
            await model.load()
            #expect(model.cards == [CardID(1), CardID(2)])
            #expect(model.state == .loaded(Self.info(of: CardID(2))))

            model.cardId = CardID(1)
            await model.load()
            #expect(model.state == .loaded(Self.info(of: CardID(1))))
        }
    }

    @Test func aDeletedCardSaysSo() async {
        await withDependencies {
            $0.statsClient.cardInfo = { _ in throw Gone() }
        } operation: {
            let model = CardInfoModel(cardId: CardID(1))
            await model.load()
            #expect(model.state == .failed("No such card"))
        }
    }

    @Test func difficultyReadsAsInAnki() {
        #expect(CardInfo.Memory(stability: 3, difficulty: 1).difficultyFraction == 0)
        #expect(CardInfo.Memory(stability: 3, difficulty: 5.5).difficultyFraction == 0.5)
        #expect(CardInfo.Memory(stability: 3, difficulty: 10).difficultyFraction == 1)
    }
}
