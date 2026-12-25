//
//  AuxLiveTests.swift
//  AnkiProtoBridgeTests
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import Foundation
import SQLite3
import SwiftProtobuf
import Testing
import AnkiKit
import AnkiProto
@testable import AnkiProtoBridge
@testable import AnkiBackend

/// One after another: the app has one RWKV at work, and so do these tests.
@Suite(.serialized) struct AuxLiveTests {

    @discardableResult
    private func addNote(
        _ backend: AnkiBackend, notetype: String = "Basic", front: String, back: String = "back"
    ) throws -> NoteID {
        let names = try backend.invoke(.notetypeNames)
        let type = try #require(names.first { $0.name == notetype })
        var template = try backend.invoke(.newNote(notetypeId: type.id))
        template.fields[0] = front
        template.fields[1] = back
        try backend.invoke(.addNote(template: template, deckId: DeckID(1)))
        let ids = try backend.invoke(.searchNoteIds(query: "deck:Default"))
        return try #require(ids.max { $0.rawValue < $1.rawValue })
    }

    @Test func findDuplicates_isEmptyWhenEveryFirstFieldIsUnique() throws {
        try withScratchCollection("aux-none") { backend, _ in
            #expect(try backend.invoke(.findDuplicates).isEmpty)

            try addNote(backend, front: "alpha")
            try addNote(backend, front: "beta")
            #expect(try backend.invoke(.findDuplicates).isEmpty)
        }
    }

    @Test func findDuplicates_groupsNotesSharingAFirstField() throws {
        try withScratchCollection("aux-groups") { backend, _ in
            let first = try addNote(backend, front: "同じ", back: "one")
            let second = try addNote(backend, front: "同じ", back: "two")
            try addNote(backend, front: "different")

            let groups = try backend.invoke(.findDuplicates)
            #expect(groups.count == 1)

            let group = try #require(groups.first)
            #expect(group.value == "同じ")
            #expect(group.noteIDs.sorted { $0.rawValue < $1.rawValue } == [first, second])
        }
    }

    @Test func findDuplicates_ignoresMarkupTheWayUpstreamDoes() throws {
        try withScratchCollection("aux-html") { backend, _ in
            let plain = try addNote(backend, front: "duplicate", back: "one")
            let marked = try addNote(backend, front: "<b>duplicate</b>", back: "two")

            let groups = try backend.invoke(.findDuplicates)
            #expect(groups.count == 1)
            #expect(groups.first?.value == "duplicate")
            #expect(groups.first?.noteIDs.sorted { $0.rawValue < $1.rawValue } == [plain, marked])
        }
    }

    @Test func findDuplicates_doesNotGroupAcrossNotetypes() throws {
        try withScratchCollection("aux-notetypes") { backend, _ in
            try addNote(backend, notetype: "Basic", front: "shared")
            try addNote(backend, notetype: "Basic (and reversed card)", front: "shared")

            #expect(try backend.invoke(.findDuplicates).isEmpty)
        }
    }

    @Test func findDuplicates_skipsBlankFirstFields() throws {
        try withScratchCollection("aux-blank") { backend, _ in
            let id = try addNote(backend, front: "placeholder", back: "one")
            var note = try backend.invoke(.getNote(id: id))
            note.fields = ["", "one"]
            try backend.invoke(.updateNote(note))

            let other = try addNote(backend, front: "placeholder2", back: "two")
            var second = try backend.invoke(.getNote(id: other))
            second.fields = ["", "two"]
            try backend.invoke(.updateNote(second))

            #expect(try backend.invoke(.findDuplicates).isEmpty)
        }
    }

    @Test func auxService_reportsAnUnknownMethodAsAnError() throws {
        try withScratchCollection("aux-unknown") { backend, _ in
            let unknown = Request<Data>(
                serviceId: ServiceID.aux,
                methodId: 99,
                encode: { Data() },
                decode: { $0 }
            )

            #expect {
                try backend.invoke(unknown)
            } throws: { error in
                guard let error = error as? BackendError else { return false }
                return error.kind == .invalidInput
                    && error.message.contains("unknown aux method 99")
            }
        }
    }

    // MARK: - mergeReviews

    /// Two copies of one collection with the notes alpha and beta, like a phone
    /// and a server that started from the same upload.
    private func withDivergedCopies(
        _ label: String, _ body: (_ here: AnkiBackend, _ other: AnkiBackend, _ closeOther: () throws -> URL) throws -> Void
    ) throws {
        try withScratchCollection(label) { here, dir in
            try addNote(here, front: "alpha")
            try addNote(here, front: "beta")
            try here.closeCollection()
            let folder = dir.appendingPathComponent("other")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appendingPathComponent("collection.anki2")
            try FileManager.default.copyItem(at: dir.appendingPathComponent("collection.anki2"), to: copy)
            try here.openCollection(in: dir)

            let other = try AnkiBackend()
            try other.openCollection(in: folder)
            try body(here, other) {
                try other.closeCollection()
                return copy
            }
        }
    }

    private func card(_ front: String, in backend: AnkiBackend) throws -> CardRecord {
        let note = try #require(try backend.invoke(.searchNoteIds(query: front)).first)
        return try backend.invoke(.getCard(id: try #require(try backend.invoke(.cardIDsOfNote(id: note)).first)))
    }

    private func answer(_ front: String, _ rating: Rating, in backend: AnkiBackend) throws {
        let id = try card(front, in: backend).id
        let queued: QueuedCardsResult = try backend.invoke(.getQueuedCards(fetchLimit: 10))
        let entry = try #require(queued.cards.first { $0.card.id == id })
        try backend.invoke(.answerReviewCard(cardId: id, rating: rating, timeSpentMs: 900, states: entry.states))
    }

    private func reviews(in backend: AnkiBackend) throws -> Int {
        Int(try backend.invoke(.graphs(search: "deck:*", days: 31)).today.answerCount)
    }

    private func change(_ sql: String, in file: URL) throws {
        var db: OpaquePointer?
        try #require(sqlite3_open(file.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(db)))")
    }

    @Test func mergeReviews_keepsTheReviewsOfBothSides() throws {
        try withDivergedCopies("merge-both") { here, other, closeOther in
            try answer("alpha", .easy, in: here)
            // The queue shows alpha first, so the other side answers both.
            try answer("alpha", .again, in: other)
            try answer("beta", .easy, in: other)
            let theirs = try card("beta", in: other)
            let mine = try card("alpha", in: here)

            let file = try closeOther()
            // Everything here happens within milliseconds, which are the ids of
            // the reviews; spread it out. Beta's review stays within its second,
            // because the database check compares it with the card's last review.
            try change("""
                update cards set mod = mod + iif(id = \(theirs.id.rawValue), 5, -100);
                update revlog set id = iif(
                    cid = \(theirs.id.rawValue), id / 1000 * 1000 + (id + 500) % 1000, id - 1000)
                """, in: file)
            try here.invoke(.mergeReviews(from: file.path))

            #expect(try reviews(in: here) == 3)
            let beta = try card("beta", in: here)
            #expect(beta.type == 2)
            #expect([beta.ivl, beta.due, beta.reps] == [theirs.ivl, theirs.due, theirs.reps])
            #expect(beta.data == theirs.data, "the FSRS memory state comes along")
            #expect(beta.usn == -1, "the change still has to sync")
            #expect(try card("alpha", in: here).due == mine.due)
            #expect(try here.invoke(.checkDatabase).isEmpty)

            try here.invoke(.mergeReviews(from: file.path))
            #expect(try reviews(in: here) == 3, "merging twice adds nothing")
        }
    }

    @Test func mergeReviews_letsTheNewerCardWin() throws {
        try withDivergedCopies("merge-newer") { here, other, closeOther in
            try answer("alpha", .easy, in: here)
            try answer("alpha", .again, in: other)
            let file = try closeOther()
            try change("update cards set mod = mod - 100; update revlog set id = id - 1000", in: file)
            try here.invoke(.mergeReviews(from: file.path))

            #expect(try card("alpha", in: here).type == 2, "the older answer must not undo the newer one")
            #expect(try reviews(in: here) == 2)
        }
    }

    @Test func mergeReviews_movesTheDueDayBetweenCollectionsOfDifferentAge() throws {
        try withDivergedCopies("merge-crt") { here, other, closeOther in
            try answer("alpha", .easy, in: other)
            let theirs = try card("alpha", in: other)
            let file = try closeOther()
            // The other collection is ten days older, so its days count from earlier.
            try change("update col set crt = crt - 864000; update cards set mod = mod + 5, due = due + 10 where type = 2", in: file)
            try here.invoke(.mergeReviews(from: file.path))
            #expect(try card("alpha", in: here).due == theirs.due)
        }
    }

    @Test func mergeReviews_leavesLearningTimestampsAndNewPositionsAlone() throws {
        try withDivergedCopies("merge-learning") { here, other, closeOther in
            try answer("alpha", .again, in: other)
            let theirs = try card("alpha", in: other)
            let position = try card("beta", in: here).due
            let file = try closeOther()
            try change("update col set crt = crt - 864000; update cards set mod = mod + 5", in: file)
            try here.invoke(.mergeReviews(from: file.path))
            #expect(theirs.due > 1_000_000_000)
            #expect(try card("alpha", in: here).due == theirs.due)
            #expect(try card("beta", in: here).due == position)
        }
    }

    @Test func mergeReviews_keepsTheSchedulingOfFilteredDeckCards() throws {
        try withDivergedCopies("merge-filtered") { here, other, closeOther in
            try answer("alpha", .easy, in: other)
            let file = try closeOther()
            try change("update cards set mod = mod + 5, odid = 1, odue = due where type = 2", in: file)
            try here.invoke(.mergeReviews(from: file.path))
            #expect(try card("alpha", in: here).type == 0)
            #expect(try reviews(in: here) == 1)
        }
    }

    @Test func mergeReviews_changesNothingWhenTheFileIsNotACollection() throws {
        try withScratchCollection("merge-bad") { backend, dir in
            try addNote(backend, front: "alpha")
            let bad = dir.appendingPathComponent("bad.anki2")
            try Data("not a database".utf8).write(to: bad)
            #expect(throws: BackendError.self) { try backend.invoke(.mergeReviews(from: bad.path)) }
            #expect(try backend.invoke(.searchNoteIds(query: "alpha")).count == 1)
        }
    }

    // MARK: - studyData

    @Test func studyData_countsTheAnswersOfTrueRetention() throws {
        try withScratchCollection("study-data") { backend, dir in
            try addNote(backend, front: "alpha")
            let beta = try addNote(backend, front: "beta")
            try backend.invoke(.addNoteTags(noteIds: [beta], tags: "Renal Shared"))
            try answer("alpha", .easy, in: backend)
            let id = try card("alpha", in: backend).id.rawValue
            try backend.closeCollection()

            // A review 3 days ago, one 40 days ago, a learning step, a
            // relearning step after a day, one while cramming, a change by hand.
            let day = 86_400_000
            let rows = [(3, 1, 1, 30, 0), (40, 3, 1, 5, 0), (3, 3, 0, -600, 0), (4, 3, 2, -90000, 0), (5, 3, 3, 30, 0), (6, 0, 4, 30, 9)]
            let reviews = rows.enumerated().map { index, row in
                "insert into revlog select id - \(row.0 * day + index), cid, -1, \(row.1), 10, \(row.3), \(row.4), 2500, \(row.2) from first"
            }
            try change(
                "create table first as select * from revlog; \(reviews.joined(separator: ";")); drop table first;"
                    + "update cards set queue = -1, lapses = 4 where id = \(id)",
                in: dir.appendingPathComponent("collection.anki2")
            )
            try backend.openCollection(in: dir)

            let data = try backend.invoke(.studyData)
            let retention = try backend.invoke(.graphs(search: "deck:*", days: 365)).trueRetention
            let tests = data.reviews.filter(\.isTest)
            #expect(data.reviews.count == 5)
            #expect(tests.count == 3)
            #expect(tests.map(\.daysAgo).sorted() == [3, 4, 40])
            #expect(tests.count(where: \.isCorrect)
                == Int(retention.allTime.youngPassed + retention.allTime.maturePassed))
            #expect(tests.count { !$0.isCorrect }
                == Int(retention.allTime.youngFailed + retention.allTime.matureFailed))
            #expect(tests.first?.seconds == 2.5)

            let started = try #require(data.cards.first { $0.id.rawValue == id })
            #expect(started.isStarted && started.isSuspended)
            #expect(started.lapses == 4)
            #expect(try #require(started.recall) > 0.9)
            let other = try #require(data.cards.first { $0.id.rawValue != id })
            #expect(!other.isStarted && other.recall == nil)
            #expect(data.notes[other.note].id == beta)
            #expect(Set(data.notes[other.note].tags.map { data.tags[$0] }) == ["Renal", "Shared"])
            #expect(data.decks[other.deck] == "Default")
        }
    }

    /// What is learned today has to come back today.
    @Test func studyData_saysThatACardInLearningIsDue() throws {
        try withScratchCollection("study-data-learning") { backend, _ in
            try addNote(backend, front: "alpha")
            try addNote(backend, front: "beta")
            #expect(try backend.invoke(.studyData).cards.allSatisfy { !$0.isDue })
            try answer("alpha", .good, in: backend)
            try answer("beta", .easy, in: backend)
            let alpha = try card("alpha", in: backend).id
            #expect(try backend.invoke(.studyData).cards.filter(\.isDue).map(\.id) == [alpha])
        }
    }

    // MARK: - memoryTrial

    @Test func memoryTrial_predictsPastAnswersAndChangesNothing() throws {
        try withScratchCollection("memory-trial") { backend, dir in
            try addNote(backend, front: "alpha")
            try addNote(backend, front: "beta")
            try answer("alpha", .easy, in: backend)
            let alpha = try card("alpha", in: backend), beta = try card("beta", in: backend)
            try backend.closeCollection()

            // Learned 60 days ago and answered every ten days since, once wrong.
            let day = 86_400_000
            let reviews = (1...6).map { step in
                "insert into revlog select id - \(step * 10 * day), cid, -1, \(step == 2 ? 1 : 3), 10, 10, 2500, 900, \(step == 6 ? 0 : 1) from first"
            }
            try change(
                "create table first as select * from revlog; update revlog set type = 1; "
                    + "\(reviews.joined(separator: ";")); drop table first",
                in: dir.appendingPathComponent("collection.anki2")
            )
            try backend.openCollection(in: dir)

            let trial = try backend.invoke(.memoryTrial(of: [
                .init(id: alpha.id, system: 0, topic: 0), .init(id: beta.id, system: 1, topic: 1),
            ]))
            // Six answers tested the memory. The first is only learned from.
            #expect(trial.predictions == 5)
            #expect(trial.days == 5)
            #expect(trial.verdict == .tooEarly)
            #expect(!trial.checks.isEnough)
            #expect(trial.gain.low <= trial.gain.high)
            #expect(trial.systems.map { $0 == nil } == [false, true])
            #expect(trial.topics.count == 2)

            for (front, before) in [("alpha", alpha), ("beta", beta)] {
                let after = try card(front, in: backend)
                #expect([after.due, after.ivl, after.reps, after.lapses] == [before.due, before.ivl, before.reps, before.lapses])
                #expect(after.mod == before.mod && after.data == before.data)
            }
        }
    }

    @Test func memoryTrial_worksWithoutAnyAnswers() throws {
        try withScratchCollection("memory-trial-empty") { backend, _ in
            let trial = try backend.invoke(.memoryTrial(of: []))
            #expect(trial.predictions == 0)
            #expect(trial.verdict == .tooEarly)
        }
    }

    // MARK: - studyTimes

    @Test func studyPace_countsTheTimeBetweenTwoCards() throws {
        try withScratchCollection("study-pace") { backend, dir in
            try addNote(backend, front: "alpha")
            #expect(try backend.invoke(.studyPace) == StudyPace(), "a typical user")
            let alpha = try card("alpha", in: backend).id.rawValue
            try backend.closeCollection()
            // Thirty-one new cards yesterday, one every 2 seconds and answered
            // in one. The first answer of a day has no time before it.
            try change(
                """
                with recursive steps(step) as (select 0 union all select step + 1 from steps where step < 30)
                insert into revlog select (strftime('%s', 'now') - 86400 + step * 2) * 1000,
                    iif(step = 0, \(alpha), step), -1, 3, 10, 10, 2500, 1000, 0 from steps
                """,
                in: dir.appendingPathComponent("collection.anki2")
            )
            try backend.openCollection(in: dir)
            let pace = try backend.invoke(.studyPace), usual = (1.0 + 30 * 2) / 31
            #expect(pace.perCard.new > usual && pace.perCard.new < 8, "far from the typical 40 already")

            try answer("alpha", .easy, in: backend)
            #expect(try backend.invoke(.studyPace).secondsToday == 0.9)
        }
    }

    // MARK: - streak

    @Test func streak_forgivesAMissedDayOnlyWithFreezes() throws {
        try withScratchCollection("streak") { backend, _ in
            let totals = [0: 5, -1: 0, -2: 3, -3: 1]
            let forgiven = try backend.invoke(.streak(totals: totals, freezes: true))
            #expect(forgiven == DayStreak(days: 3, frozen: [-1]))
            let strict = try backend.invoke(.streak(totals: totals, freezes: false))
            #expect(strict == DayStreak(days: 1))
            let none = try backend.invoke(.streak(totals: [:], freezes: true))
            #expect(none == DayStreak())
        }
    }

    // MARK: - finishDeck

    @Test func finishDeck_countsTheStartedCardsOfTheDeckAndOfThoseBelow() throws {
        try withScratchCollection("finish-deck") { backend, dir in
            try addNote(backend, front: "alpha")
            let alpha = try card("alpha", in: backend).id
            func add(_ name: String) throws -> DeckID {
                try backend.invoke(.addDeck(template: backend.invoke(.newDeck), name: name))
            }
            let heart = try add("Heart"), murmurs = try add("Heart::Murmurs"), burn = try add("Heartburn")
            func finish() throws -> DeckFinish {
                try backend.invoke(.finishDeck(heart, newCards: 100, startedToday: 0, limit: 20))
            }
            let typical = try finish()
            #expect(typical.plans.map(\.days) == [35, 18, 12, 9, 7, 6, 5])
            #expect(typical.usualDays == nil && !typical.isSettled)
            #expect(typical.likely.lowerBound < 1 && typical.likely.upperBound > 1)
            #expect(typical.plans.allSatisfy { (30 * 100...300 * 100).contains($0.seconds) }, "\(typical)")

            // Answered on each of the last ten days.
            try backend.closeCollection()
            try change(
                """
                with recursive days(ago) as (select 1 union all select ago + 1 from days where ago < 10)
                insert into revlog select (strftime('%s', 'now') - 86400 * ago) * 1000,
                    \(alpha.rawValue), -1, 3, 1, 1, 2500, 9000, 0 from days
                """,
                in: dir.appendingPathComponent("collection.anki2")
            )
            try backend.openCollection(in: dir)
            let without = try finish()
            #expect(without.usualDays == 7 && without.isSettled, "the days of all decks")
            try backend.invoke(.setDeck(cardIds: [alpha], deckId: heart))
            let with = try finish()
            #expect(with != without)
            try backend.invoke(.setDeck(cardIds: [alpha], deckId: murmurs))
            #expect(try finish() == with, "a deck below")
            try backend.invoke(.setDeck(cardIds: [alpha], deckId: burn))
            #expect(try finish() == without, "a name that only begins alike")
        }
    }

    // MARK: - RWKV

    /// A network whose numbers are nearly all zero. It expects 75% of every
    /// card today, and about as much on any later day.
    private func emptyWeights() -> Data {
        var tensors: [(String, [UInt32])] = []
        func add(_ name: String, _ shape: UInt32...) { tensors.append((name, shape)) }
        func linear(_ name: String, _ out: UInt32, _ into: UInt32, bias: Bool = true) {
            add("\(name).weight", out, into)
            if bias { add("\(name).bias", out) }
        }
        func norm(_ name: String, _ size: UInt32) {
            add("\(name).weight", size)
            add("\(name).bias", size)
        }
        linear("features2card.0", 128, 92)
        norm("features2card.2", 128)
        linear("features2card.3", 64, 128)
        norm("prehead_norm", 64)
        linear("head_p.0", 128, 64)
        linear("p_linear", 4, 128)
        linear("head_w.0", 64, 64)
        norm("head_w.2", 64)
        linear("head_w.4", 128, 64)
        for name in ["gru_w", "gru_s", "gru_d"] {
            add("\(name)_weight", 3, 128)
            add("\(name)_bias", 3)
        }
        for (stream, layers) in [2, 4, 1, 3, 3].enumerated() {
            for layer in 0..<layers {
                let block = "rwkv_modules.\(stream).blocks.\(layer)", time = "\(block).time_mixer"
                norm("\(time).layer_norm", 64)
                norm("\(time).out_group_norm", 64)
                add("\(time).rkvdag_lerp", 8, 1, 1, 64)
                add("\(time).bonus", 1, 1, 4, 16)
                for name in ["W_r", "W_k", "W_v", "W_o"] { linear("\(time).\(name)", 64, 64, bias: false) }
                for name in ["k_scale_linear", "v_scale_linear"] { linear("\(time).\(name)", 4, 64) }
                linear("\(time).v_lora_simple.A", layer == 0 ? 1 : 2, layer == 0 ? 1 : 64, bias: false)
                linear("\(time).v_lora_simple.B_and_lamb", layer == 0 ? 1 : 64, layer == 0 ? 1 : 2)
                for name in ["a_lora_simple", "d_lora_mlp"] {
                    linear("\(time).\(name).A", 4, 64, bias: false)
                    linear("\(time).\(name).B_and_lamb", 64, 4)
                }
                linear("\(time).lora_A_g", 4, 64, bias: false)
                linear("\(time).lora_B_g", 64, 4, bias: false)
                let channel = "\(block).channel_mixer"
                let size: UInt32 = [[0, 0], [1, 0], [1, 3], [2, 0]].contains([stream, layer]) ? 64 : 1
                norm("\(channel).layer_norm", size)
                add("\(channel).lerp_k", 1, 1, size)
                for name in ["W_k", "W_v"] { linear("\(channel).\(name)", size, size, bias: false) }
            }
        }
        var file = Data("ARWKVWEIGHTS1".utf8)
        func append(_ number: some FixedWidthInteger) { withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) } }
        append(UInt32(tensors.count))
        for (name, shape) in tensors {
            append(UInt16(name.utf8.count))
            file.append(contentsOf: name.utf8)
            append(UInt8(shape.count))
            shape.forEach { append($0) }
            // How fast it forgets: hardly.
            let number = name == "gru_d_bias" ? Float(-3.8) : 0
            for _ in 0..<shape.reduce(1, *) { append(number.bitPattern) }
        }
        return file
    }

    /// Forgetting after one day and never after ten is what FSRS cannot
    /// believe, so here even an empty network has to be better. The card
    /// "never seen" has no answers.
    private func withAnswersForRwkv(_ name: String, _ test: (AnkiBackend, URL) throws -> Void) throws {
        try withScratchCollection(name) { backend, dir in
            for number in 1...20 { try addNote(backend, front: "card \(number)") }
            try addNote(backend, front: "never seen")
            let new = try card("never", in: backend).id
            let weights = dir.appendingPathComponent("weights.bin")
            try emptyWeights().write(to: weights)
            try backend.closeCollection()
            try change(
                """
                with recursive steps(step) as (select 0 union all select step + 1 from steps where step < 71),
                    learned(id, place) as (select id, row_number() over (order by id) from cards where id != \(new.rawValue))
                insert into revlog select
                    (strftime('%s', 'now') - 86400 * (420 - step / 2 * 11 - step % 2 - place % 7)) * 1000 + place,
                    id, -1, iif(step % 2 = 1 and (place + step / 2) % 2 = 1, 1, 3), 10, 10, 2500, 900, step > 0
                from steps, learned;
                update cards set type = 2, queue = 2, ivl = 100, due = 0, factor = 2500, reps = 72,
                    data = '{"s":100.0,"d":5.0}' where id != \(new.rawValue);
                """,
                in: dir.appendingPathComponent("collection.anki2")
            )
            try backend.openCollection(in: dir)
            try save(in: backend)
            try test(backend, weights)
        }
    }

    /// Where the network keeps what it learned from the scratch collection.
    private func memory(for weights: URL) -> String { weights.deletingPathExtension().path + ".memory" }

    /// Saves the options of the deck, as the app does.
    private func save(
        in backend: AnkiBackend, mode: UpdateDeckConfigsMode = .normal, fsrs: Bool = true, reschedule: Bool = false,
        _ change: (inout DeckConfig.Config, inout DeckConfigsForUpdate.CurrentDeck.Limits) -> Void = { _, _ in }
    ) throws {
        let context = try backend.invoke(.deckConfigsForUpdate(deckId: DeckID(1)))
        let deck = try #require(context.currentDeck)
        var preset = try #require(context.allConfig.first { $0.config.id == deck.configID }).config
        var limits = deck.limits ?? .init()
        change(&preset.config, &limits)
        try backend.invoke(.updateDeckConfigs(UpdateDeckConfigsRequest(
            targetDeckID: DeckID(1), configs: [preset], mode: mode, limits: limits, fsrs: fsrs, fsrsReschedule: reschedule
        )))
    }

    /// Upstream leaves such cards out. `anki-optimize-suspended.patch` changes that.
    @Test func updateDeckConfigs_optimizesAllPresetsWithSuspendedCardsToo() throws {
        try withAnswersForRwkv("optimize-suspended") { backend, _ in
            func weights() throws -> [Float] {
                try #require(try backend.invoke(.deckConfigsForUpdate(deckId: DeckID(1))).allConfig.first).config.config.fsrsParams6
            }
            try backend.invoke(.suspendCards(cardIds: try backend.invoke(.searchCardIds(query: "deck:*"))))
            #expect(try weights().isEmpty)
            try save(in: backend, mode: .computeAllParams)
            #expect(try weights().count == 21)
        }
    }

    @Test func engineDuel_handsOverTheChancesOfTheBetterEngineAndChangesNothing() throws {
        try withAnswersForRwkv("engine-duel") { backend, weights in
            let new = try card("never", in: backend).id
            let before = try backend.invoke(.studyData)

            let duel = try backend.invoke(.engineDuel(weights: weights.path, memory: memory(for: weights)))
            for contest in [duel.known, duel.dates] {
                #expect(contest.verdict == .passed)
                #expect(contest.checks == .init(isEnough: true, isBetter: true, isSteady: true, isCurrent: true))
                let gain = contest.gain
                #expect(gain.low > 0 && gain.low < gain.share && gain.share < gain.high)
                #expect(contest.periods.count == 5 && contest.periods.allSatisfy { $0 > 0 })
            }
            #expect(duel.predictions >= 1000 && duel.days >= 30)
            #expect(duel.comingBack.answers == 0)
            #expect(duel.sure == .init(answers: 0, recalled: 0, holds: false), "it never says more than 75%")
            for promises in [duel.promises.rwkv, duel.promises.fsrs] {
                #expect(promises.count == 5 && promises.reduce(0) { $0 + $1.answers } == duel.predictions)
            }
            #expect(duel.promises.rwkv.miss < duel.promises.fsrs.miss)
            #expect(duel.recall.count == 20 && duel.recall[new] == nil)
            #expect(duel.recall.values.allSatisfy { abs($0 - 0.75) < 0.001 })
            #expect(try backend.invoke(.studyData) == before)
        }
    }

    @Test func engineDuel_refusesAFileThatIsNoNetwork() throws {
        try withScratchCollection("engine-duel-bad") { backend, dir in
            let weights = dir.appendingPathComponent("weights.bin")
            #expect(throws: BackendError.self) { try backend.invoke(.engineDuel(weights: weights.path, memory: memory(for: weights))) }
            try Data("404: Not Found".utf8).write(to: weights)
            #expect(throws: BackendError.self) { try backend.invoke(.engineDuel(weights: weights.path, memory: memory(for: weights))) }
            try emptyWeights().write(to: weights)
            #expect(try backend.invoke(.engineDuel(weights: weights.path, memory: memory(for: weights))).known.verdict == .tooEarly)
        }
    }

    @Test func rwkvStates_setTheDateOnceRwkvIsReadyAndBetter() throws {
        try withAnswersForRwkv("rwkv-states") { backend, weights in
            func states(_ card: CardID) throws -> ReviewSchedulingStates? {
                try backend.invoke(.rwkvStates(weights: weights.path, cardId: card, timeSpentMs: 5000))
            }
            func waits(_ states: ReviewSchedulingStates) throws -> String? {
                try backend.invoke(.describeNextStates(states))[.good]?.filter { $0 != "\u{2068}" && $0 != "\u{2069}" }
            }
            let queue: QueuedCardsResult = try backend.invoke(.getQueuedCards(fetchLimit: 30))
            let first = try #require(queue.cards.first), known = first.card.id
            #expect(try states(known) == nil, "it has not gone through the answers yet")
            try backend.invoke(.startRwkv(weights: weights.path, memory: memory(for: weights)))
            #expect(try backend.invoke(.rwkvStates(weights: "/other", cardId: known, timeSpentMs: nil)) == nil)

            // It never expects 90%, so every card has to come back at once. The
            // engine keeps the buttons a day apart. FSRS would wait longer.
            #expect(try waits(first.states) != "2d")
            let byRwkv = try #require(try states(known))
            #expect(try waits(byRwkv) == "2d")
            try backend.invoke(.answerReviewCard(cardId: known, rating: .good, timeSpentMs: 5000, states: byRwkv))
            #expect(try backend.invoke(.getCard(id: known)).ivl == 2)

            // Another answer follows, one is taken back, and a new card counts too.
            #expect(try states(queue.cards[1].card.id) != nil)
            _ = try backend.invoke(.undoLastAction)
            #expect(try backend.invoke(.getCard(id: known)).ivl == 100)
            #expect(try states(known) != nil)
            #expect(try states(try card("never", in: backend).id) != nil)

            // Nobody told it that this card starts over.
            try backend.invoke(.scheduleCardsAsNew(cardIds: [known], log: true))
            #expect(try states(known) == nil)
        }
    }

    @Test func rwkvGoesOnFromWhatItKept() throws {
        try withAnswersForRwkv("rwkv-memory") { backend, weights in
            /// Under another name it starts over, as when the app is opened again.
            func again(_ name: String) throws -> EngineDuel {
                let copy = weights.deletingLastPathComponent().appendingPathComponent(name)
                try FileManager.default.copyItem(at: weights, to: copy)
                return try backend.invoke(.engineDuel(weights: copy.path, memory: memory(for: weights)))
            }
            func same(_ a: EngineDuel, _ b: EngineDuel) -> Bool {
                a.known == b.known && a.dates == b.dates && a.promises == b.promises
                    && a.recall.allSatisfy { abs($1 - (b.recall[$0] ?? 0)) < 0.001 }
            }
            let file = URL(filePath: memory(for: weights))
            let first = try backend.invoke(.engineDuel(weights: weights.path, memory: file.path))
            let kept = try Data(contentsOf: file)
            #expect(same(try again("second"), first))
            #expect(try Data(contentsOf: file) == kept, "nothing new to keep")

            // A damaged file is made again.
            try kept.prefix(kept.count / 2).write(to: file)
            #expect(same(try again("third"), first))
            #expect(try Data(contentsOf: file).count == kept.count)

            // Another past, though the file is there.
            try save(in: backend) { options, _ in options.ignoreRevlogsBeforeDate = "2090-01-01" }
            #expect(try again("fourth").predictions == 0)
        }
    }

    @Test func rwkvGetsReadyWhileTheCollectionIsInUse() throws {
        try withAnswersForRwkv("rwkv-beside") { backend, weights in
            let memory = memory(for: weights), isDone = DispatchSemaphore(value: 0)
            let result = try backend.exclusively {
                DispatchQueue.global().async {
                    _ = try? backend.invoke(.startRwkv(weights: weights.path, memory: memory))
                    isDone.signal()
                }
                return isDone.wait(timeout: .now() + 30)
            }
            #expect(result == .success)
            let known = try card("\"card 1\"", in: backend).id
            #expect(try backend.invoke(.rwkvStates(weights: weights.path, cardId: known, timeSpentMs: nil)) != nil)
        }
    }

    @Test func rwkvCard_tellsTheChanceTheCurveAndWhoSetTheDate() throws {
        try withAnswersForRwkv("rwkv-card") { backend, weights in
            func info(_ card: CardID) throws -> RwkvCard? {
                try backend.invoke(.rwkvCard(weights: weights.path, cardId: card))
            }
            // The first check adds the time of the last answer, which these cards lack.
            let repaired = try backend.invoke(.checkDatabase)
            #expect(repaired.count == 1 && repaired[0].contains("last review time"), "\(repaired)")
            let known = try card("\"card 1\"", in: backend).id, new = try card("never", in: backend).id
            #expect(try info(known) == nil, "it is not ready")
            try backend.invoke(.startRwkv(weights: weights.path, memory: memory(for: weights)))

            let before = try #require(try info(known))
            #expect(abs(try #require(before.recall) - 0.75) < 0.001)
            let curve = try #require(before.curve), since = try #require(before.since)
            #expect(curve.lasts > 0 && curve.lasts < 1 && curve.span >= max(7, since))
            #expect(curve.recall.count == 41 && curve.recall == curve.recall.sorted(by: >))
            #expect(before.dateBy == .fsrs)
            #expect(try info(new) == RwkvCard(recall: nil, curve: nil, since: nil, dateBy: nil))

            func answer() throws {
                let states = try #require(try backend.invoke(
                    .rwkvStates(weights: weights.path, cardId: known, timeSpentMs: 5000)
                ))
                try backend.invoke(.answerReviewCard(cardId: known, rating: .good, timeSpentMs: 5000, states: states))
            }
            try answer()
            let after = try #require(try info(known))
            #expect(after.dateBy == .rwkv)
            #expect(try #require(after.since) < 0.01)
            _ = try backend.invoke(.undoLastAction)
            #expect(try info(known)?.dateBy == .fsrs)
            try answer()
            #expect(try backend.invoke(.checkDatabase).isEmpty, "Anki accepts what was written into the card")
            try backend.invoke(.setDueDate(cardIds: [known], days: "5"))
            #expect(try info(known)?.dateBy == nil, "the user moved it")
        }
    }

    @Test func rwkvFading_goesFromWeakToStrong() throws {
        try withAnswersForRwkv("rwkv-fading") { backend, weights in
            let cards = try backend.invoke(.searchCardIds(query: "is:review"))
            #expect(try backend.invoke(.rwkvFading(weights: weights.path, cardIds: cards)).isEmpty, "it is not ready")
            try backend.invoke(.startRwkv(weights: weights.path, memory: memory(for: weights)))
            let curves = try backend.invoke(.rwkvFading(weights: weights.path, cardIds: cards))
            #expect(curves.count == 3 && curves.map(\.lasts) == curves.map(\.lasts).sorted())
            #expect(curves.allSatisfy { $0.span == 7 && $0.recall.count == 41 })
            #expect(try backend.invoke(.rwkvFading(weights: weights.path, cardIds: [])).isEmpty)
        }
    }

    /// The network forgets so slowly that 90% are gone in minutes and 70% last
    /// for three months.
    @Test func rwkvStates_followTheOptionsOfTheDeck() throws {
        try withAnswersForRwkv("rwkv-options") { backend, weights in
            /// The days that Good gives, 0 for a step of minutes.
            func good(_ card: CardID) throws -> Double? {
                let states = try backend.invoke(.rwkvStates(weights: weights.path, cardId: card, timeSpentMs: nil))
                guard let label = try states.flatMap({ try backend.invoke(.describeNextStates($0))[.good] }) else { return nil }
                let number = try #require(Double(label.filter { $0.isNumber || $0 == "." }))
                return label.hasSuffix("mo") ? number * 30.4 : label.hasSuffix("d") ? number : 0
            }
            // 97 days with fuzz. Anki keeps it from falling below the last 100 and
            // Good longer than Hard, so it may be a few more.
            let threeMonths = 85.0...120.0, twentyDays = 17.0...20.0
            let known = try card("\"card 1\"", in: backend).id, new = try card("never", in: backend).id
            try backend.invoke(.startRwkv(weights: weights.path, memory: memory(for: weights)))
            #expect(try good(known) == 2)
            #expect(try good(new) == 0, "a learning step is left")

            try save(in: backend) { $1.desiredRetention = 0.7 }
            #expect(threeMonths.contains(try #require(try good(known))))
            try save(in: backend) { options, _ in (options.maximumReviewInterval, options.learnSteps) = (20, []) }
            #expect(twentyDays.contains(try #require(try good(known))))
            #expect(twentyDays.contains(try #require(try good(new))))

            // The past of these cards began before that day.
            try save(in: backend) { options, _ in options.ignoreRevlogsBeforeDate = "2024-01-01" }
            #expect(try good(known) == nil, "it has to go through the answers again")
            try backend.invoke(.startRwkv(weights: weights.path, memory: memory(for: weights)))
            #expect(twentyDays.contains(try #require(try good(known))))
            try save(in: backend) { options, _ in
                options.ignoreRevlogsBeforeDate = Date.now.addingTimeInterval(-86400 * 200).formatted(.iso8601.year().month().day())
            }
            #expect(try backend.invoke(.engineDuel(weights: weights.path, memory: memory(for: weights))).predictions == 0)
            #expect(try good(known) == nil)
            try save(in: backend) { options, _ in options.ignoreRevlogsBeforeDate = "" }

            #expect(try backend.invoke(.engineDuel(weights: weights.path, memory: memory(for: weights))).isFsrsOn)
            #expect(twentyDays.contains(try #require(try good(known))))
            try save(in: backend, fsrs: false)
            #expect(try !backend.invoke(.engineDuel(weights: weights.path, memory: memory(for: weights))).isFsrsOn)
            #expect(try good(known) == nil)
        }
    }

    @Test func rwkvSetsTheDatesWhenNewOptionsMoveThem() throws {
        try withAnswersForRwkv("rwkv-reschedule") { backend, weights in
            func moved(to retention: Float) throws -> [Int] {
                try save(in: backend, reschedule: true) { $1.desiredRetention = retention }
                return try backend.invoke(.searchCardIds(query: "is:review")).map { Int(try backend.invoke(.getCard(id: $0)).ivl) }
            }
            let byFsrs = try moved(to: 0.7)
            _ = try moved(to: 0.9)
            try backend.invoke(.startRwkv(weights: weights.path, memory: memory(for: weights)))
            let byRwkv = try moved(to: 0.7)
            #expect(byRwkv.count == 20 && byRwkv.allSatisfy { (85...105).contains($0) }, "\(byRwkv)")
            #expect(!byFsrs.contains { (85...105).contains($0) }, "\(byFsrs)")
        }
    }

    @Test func studyData_knowsTheOptionsOfEachDeck() throws {
        try withScratchCollection("study-options") { backend, _ in
            #expect(try backend.invoke(.studyData).options == [0: .init(newLimit: 20, reviewLimit: 200)])
            try save(in: backend) {
                ($0.reviewsPerDay, $0.desiredRetention) = (30, 0.8)
                ($1.new, $1.desiredRetention) = (50, 0.95)
            }
            let options = try #require(try backend.invoke(.studyData).options[0])
            #expect(options == .init(newLimit: 30, reviewLimit: 30, desiredRetention: 0.95))
        }
    }

    @Test func rwkvStates_leaveTheDatesToFsrsUntilRwkvIsProven() throws {
        try withScratchCollection("rwkv-unproven") { backend, dir in
            try addNote(backend, front: "alpha")
            let weights = dir.appendingPathComponent("weights.bin")
            try emptyWeights().write(to: weights)
            try backend.invoke(.startRwkv(weights: weights.path, memory: memory(for: weights)))
            let alpha = try card("alpha", in: backend).id
            #expect(try backend.invoke(.rwkvStates(weights: weights.path, cardId: alpha, timeSpentMs: nil)) == nil)
        }
    }

    // MARK: - deckFileProgress

    private func exportDefaultDeck(of backend: AnkiBackend, to file: URL, scheduling: Bool = true, legacy: Bool = false) throws -> String {
        _ = try backend.invoke(.exportAnkiPackage(
            deckId: DeckID(1), outPath: file.path, withScheduling: scheduling,
            withDeckConfigs: false, withMedia: false, legacy: legacy
        ))
        return file.path
    }

    private func newCardsToday(in backend: AnkiBackend) throws -> Int32 {
        try backend.invoke(Request<Int32>(
            serviceId: ServiceID.scheduler,
            methodId: 10, // CountsForDeckToday, which the app itself does not use
            encode: { try Anki_Decks_DeckId.with { $0.did = 1 }.serializedData() },
            decode: { try Anki_Scheduler_CountsForDeckTodayResponse(serializedBytes: $0).new }
        ))
    }

    @Test(arguments: [false, true])
    func deckFileProgress_bringsReviewsOverForCardsThatAreHere(legacy: Bool) throws {
        try withDivergedCopies("deck-file") { here, other, closeOther in
            try answer("alpha", .easy, in: other)
            let theirs = try card("alpha", in: other)
            let folder = try closeOther().deletingLastPathComponent()
            let file = folder.appendingPathComponent("deck.apkg")
            try other.openCollection(in: folder)
            let path = try exportDefaultDeck(of: other, to: file, legacy: legacy)

            #expect(try here.invoke(.deckFileProgress(path: path, take: false)) == 1)
            #expect(try card("alpha", in: here).type == 0, "counting changes nothing")
            #expect(try reviews(in: here) == 0)

            #expect(try here.invoke(.deckFileProgress(path: path, take: true)) == 1)
            _ = try here.invoke(.importAnkiPackage(path: path, withScheduling: true, withDeckConfigs: false))
            let mine = try card("alpha", in: here)
            #expect(mine.type == theirs.type)
            #expect([mine.ivl, mine.reps, mine.due] == [theirs.ivl, theirs.reps, theirs.due])
            #expect(try reviews(in: here) == 1)
            #expect(try newCardsToday(in: here) == 1, "the daily limit counts the card")
            #expect(try here.invoke(.deckFileProgress(path: path, take: false)) == 0)
            #expect(try here.invoke(.checkDatabase).isEmpty)
        }
    }

    @Test func deckFileProgress_ignoresAFileExportedWithoutProgress() throws {
        try withDivergedCopies("deck-file-plain") { here, other, closeOther in
            try answer("alpha", .easy, in: here)
            try answer("alpha", .easy, in: other)
            let folder = try closeOther().deletingLastPathComponent()
            let file = folder.appendingPathComponent("deck.apkg")
            try other.openCollection(in: folder)
            let path = try exportDefaultDeck(of: other, to: file, scheduling: false)
            #expect(try here.invoke(.deckFileProgress(path: path, take: true)) == 0)
            #expect(try card("alpha", in: here).type == 2)
        }
    }

    @Test func deckFileProgress_reportsAFileThatIsNotADeck() throws {
        try withScratchCollection("deck-file-bad") { backend, dir in
            let bad = dir.appendingPathComponent("bad.apkg")
            try Data("not a deck".utf8).write(to: bad)
            #expect { try backend.invoke(.deckFileProgress(path: bad.path, take: true)) } throws: {
                ($0 as? BackendError)?.kind == .importError
            }
        }
    }
}
