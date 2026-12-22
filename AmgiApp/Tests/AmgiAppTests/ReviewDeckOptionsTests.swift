//
//  ReviewDeckOptionsTests.swift
//  AmgiAppTests
//

import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import Testing
@testable import ReviewCore

/// The options a deck saves and the review screen has to follow.
@MainActor
@Suite struct ReviewDeckOptionsTests {
    /// Runs `body` on a started session whose deck has `options`.
    private func withSession(
        _ options: DeckConfig.Config,
        cards: Int = 3,
        front: String = "<p>front</p>",
        back: String = "<p>back</p>",
        configure: (inout DependencyValues) -> Void = { _ in },
        _ body: (ReviewSession) async throws -> Void
    ) async throws {
        let gathers = Tally()
        try await withDependencies {
            stubReviewClients(&$0, gathers: gathers) { gather in
                let left = Array((1...cards).dropFirst(gather - 1))
                return stubQueue(left.map { stubCard(Int64($0), note: Int64($0) + 100) }, new: left.count)
            }
            $0.decksService.getDeckConfig = { _ in DeckConfig(config: options) }
            $0.cardRenderingService.renderCard = { _ in
                RenderedCard(frontHTML: front, backHTML: back, cardCSS: "")
            }
            configure(&$0)
        } operation: {
            let session = ReviewSession(deckId: DeckID(1))
            session.start()
            try #require(await wait { session.currentCardId == CardID(1) && !session.isAdvancing })
            try await body(session)
        }
    }

    private func wait(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<4000 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    private static func advancing(
        question: Float = 0.02, answer: Float = 0.02,
        questionAction: QuestionAction = .showAnswer, answerAction: AnswerAction = .showReminder,
        waitForAudio: Bool = false
    ) -> DeckConfig.Config {
        DeckConfig.Config(
            secondsToShowQuestion: question, secondsToShowAnswer: answer,
            questionAction: questionAction, answerAction: answerAction, waitForAudio: waitForAudio
        )
    }

    // MARK: - Which preset

    @Test func aCardInAFilteredDeckFollowsItsHomeDeck() async throws {
        var card = CardRecord(id: CardID(1), nid: NoteID(1), did: DeckID(5), mod: 0)
        #expect(card.homeDeckID == DeckID(5))
        card.odid = DeckID(9)
        #expect(card.homeDeckID == DeckID(9))
    }

    @Test func theDeckOptionsAreReadOncePerDeck() async throws {
        let reads = Tally()
        try await withSession(.init(), configure: {
            $0.decksService.getDeckConfig = { _ in
                reads.bump()
                return DeckConfig(config: .init(showTimer: true))
            }
        }) { session in
            #expect(session.deckOptions.showTimer)
            for id in 2...3 {
                session.answer(rating: .good)
                try #require(await wait { session.currentCardId == CardID(Int64(id)) && !session.isAdvancing })
            }
            // The first card's read, and at most the one its prefetch started before that landed.
            #expect(reads.count <= 2)
        }
    }

    @Test func aDeckWhoseOptionsCannotBeReadIsStillStudied() async throws {
        struct Unreadable: Error {}
        try await withSession(.init(), configure: {
            $0.decksService.getDeckConfig = { _ in throw Unreadable() }
        }) { session in
            #expect(session.frontHTML == "<p>front</p>")
            #expect(!session.deckOptions.disableAutoplay)
        }
    }

    // MARK: - Timer

    @Test func theTimerStopsOnTheAnswerOnlyIfTheDeckSaysSo() async throws {
        for stops in [true, false] {
            try await withSession(.init(capAnswerTimeToSecs: 60, showTimer: true, stopTimerOnAnswer: stops)) { session in
                #expect(session.isTimerRunning)
                session.revealAnswer()
                let shown = session.timeOnCard
                try await Task.sleep(for: .milliseconds(30))
                #expect((session.timeOnCard == shown) == stops)
                #expect(session.isTimerRunning != stops)
            }
        }
    }

    @Test func theTimerEndsAtTheLongestTimeTheDeckRecords() async throws {
        try await withSession(.init(capAnswerTimeToSecs: 1, showTimer: true)) { session in
            session.reviewStartTime = .now - .seconds(30)
            #expect(session.timeOnCard == .seconds(1))
            #expect(!session.isTimerRunning)
        }
    }

    // MARK: - Sounds

    @Test func soundsFollowTheSideAndTheDeck() async throws {
        let front = "[sound:q.mp3]", back = "[sound:q.mp3]<hr>[sound:a.mp3]"
        try await withSession(.init(), front: front, back: back) { session in
            #expect(session.soundFiles(replaying: false) == ["q.mp3"])
            session.revealAnswer()
            #expect(session.soundFiles(replaying: false) == ["a.mp3"])
            #expect(session.soundFiles(replaying: true) == ["q.mp3", "a.mp3"])
        }
        try await withSession(
            .init(disableAutoplay: true, skipQuestionWhenReplayingAnswer: true), front: front, back: back
        ) { session in
            #expect(session.soundFiles(replaying: false).isEmpty)
            #expect(session.soundFiles(replaying: true) == ["q.mp3"])
            session.revealAnswer()
            #expect(session.soundFiles(replaying: false).isEmpty)
            #expect(session.soundFiles(replaying: true) == ["a.mp3"])
        }
    }

    // MARK: - Auto advance

    @Test func cardsStayPutUntilAutoAdvanceIsTurnedOn() async throws {
        try await withSession(Self.advancing()) { session in
            try await Task.sleep(for: .milliseconds(80))
            #expect(!session.showAnswer)
            session.toggleAutoAdvance()
            #expect(session.studyNotice?.kind == .autoAdvanceOn)
            try #require(await wait { session.showAnswer })
            try #require(await wait { session.studyNotice?.kind == .answerTimeUp })
            #expect(session.currentCardId == CardID(1))
            session.toggleAutoAdvance()
            #expect(session.studyNotice?.kind == .autoAdvanceOff)
        }
    }

    @Test(arguments: [(AnswerAction.answerAgain, Rating.again), (.answerHard, .hard), (.answerGood, .good)])
    func autoAdvanceGradesTheWholeDeck(action: AnswerAction, rating: Rating) async throws {
        let grades = LockIsolated<[Rating]>([])
        try await withSession(Self.advancing(answerAction: action), configure: {
            $0.schedulerService.answerReviewCard = { _, rating, _, _ in grades.withValue { $0.append(rating) } }
        }) { session in
            session.toggleAutoAdvance()
            try #require(await wait { session.isFinished })
            #expect(grades.value == [rating, rating, rating])
        }
    }

    @Test func autoAdvanceBuriesWithoutGrading() async throws {
        let buried = LockIsolated<[CardID]>([])
        try await withSession(Self.advancing(answerAction: .buryCard), configure: {
            $0.cardClient.bury = { ids in buried.withValue { $0 += ids } }
        }) { session in
            session.toggleAutoAdvance()
            try #require(await wait { session.isFinished })
            #expect(buried.value == [CardID(1), CardID(2), CardID(3)])
            #expect(session.sessionStats.reviewed == 0)
        }
    }

    @Test func theQuestionReminderLeavesTheAnswerHidden() async throws {
        try await withSession(Self.advancing(questionAction: .showReminder)) { session in
            session.toggleAutoAdvance()
            try #require(await wait { session.studyNotice?.kind == .questionTimeUp })
            #expect(!session.showAnswer)
        }
    }

    @Test func autoAdvanceWaitsForTheSoundToEnd() async throws {
        try await withSession(Self.advancing(waitForAudio: true)) { session in
            session.updateAudioPlaying(true)
            session.toggleAutoAdvance()
            try await Task.sleep(for: .milliseconds(100))
            #expect(!session.showAnswer)
            session.updateAudioPlaying(false)
            #expect(session.showAnswer)
        }
        try await withSession(Self.advancing()) { session in
            session.updateAudioPlaying(true)
            session.toggleAutoAdvance()
            try #require(await wait { session.showAnswer }, "this deck does not wait")
        }
    }

    @Test func aCoveredCardDoesNotAdvance() async throws {
        try await withSession(Self.advancing()) { session in
            session.isAutoAdvanceHeld = true
            session.toggleAutoAdvance()
            try await Task.sleep(for: .milliseconds(100))
            #expect(!session.showAnswer)
            session.isAutoAdvanceHeld = false
            try #require(await wait { session.showAnswer })
        }
    }

    @Test func aDeckWithoutTimesSaysSo() async throws {
        try await withSession(Self.advancing(question: 0, answer: 0)) { session in
            session.toggleAutoAdvance()
            #expect(session.studyNotice?.kind == .autoAdvanceHasNoTimes)
            try await Task.sleep(for: .milliseconds(50))
            #expect(!session.showAnswer)
        }
    }
}
