//
//  StudyMomentumTests.swift
//  AmgiAppTests
//

import ReviewCore
import Testing

struct StudyMomentumTests {
    /// The celebrations of `answers`, in order.
    private func run(_ momentum: inout StudyMomentum, _ answers: [Bool], goal: Int = 1000) -> [Celebration] {
        answers.compactMap { momentum.answered(correctly: $0, goal: goal) }
    }

    @Test func aRunIsCelebratedAtFiveAndEveryTen() {
        var momentum = StudyMomentum()
        #expect(run(&momentum, Array(repeating: true, count: 20)) == [.combo(5), .combo(10), .combo(20)])
        #expect(run(&momentum, [false]).isEmpty)
        #expect(momentum.combo == 0)
        #expect(momentum.bestCombo == 20)
    }

    @Test func theFirstAnswerOfTheDayExtendsTheStreak() {
        var momentum = StudyMomentum()
        momentum.dayRead(answers: 0, streak: 6)
        #expect(momentum.streak == 6)
        #expect(run(&momentum, [false, true]) == [.streak(7)])
        #expect(momentum.streak == 7)
        #expect(Celebration.streak(7).isBig)
        #expect(!Celebration.streak(8).isBig)
    }

    @Test func aDayThatHasAnswersKeepsItsStreak() {
        var momentum = StudyMomentum()
        momentum.dayRead(answers: 12, streak: 6)
        #expect(run(&momentum, [true]).isEmpty)
        #expect(momentum.streak == 6)
        #expect(momentum.answersToday == 13)
    }

    @Test func theGoalIsCelebratedOnceAlsoAfterAnUndo() {
        var momentum = StudyMomentum()
        momentum.dayRead(answers: 48, streak: 3)
        #expect(run(&momentum, [true, true], goal: 50) == [.goal(50)])
        momentum.undone()
        #expect(momentum.answersToday == 49)
        #expect(run(&momentum, [true, true], goal: 50).isEmpty)
    }

    @Test func undoBringsTheRunBack() {
        var momentum = StudyMomentum()
        _ = run(&momentum, [true, true, true, false])
        momentum.undone()
        #expect(momentum.combo == 3)
        momentum.undone()
        #expect(momentum.combo == 3)
    }

    @Test func withoutTheDayOnlyRunsCount() {
        var momentum = StudyMomentum()
        #expect(run(&momentum, [true], goal: 1).isEmpty)
        #expect(momentum.streak == nil)
    }
}
