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

@Suite struct AuxLiveTests {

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

    // MARK: - engineDuel

    /// A network whose numbers are all zero. It expects 75% of every card.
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
            file.append(Data(count: 4 * Int(shape.reduce(1, *))))
        }
        return file
    }

    /// Forgetting after one day and never after ten is what FSRS cannot
    /// believe, so here even an empty network has to be better.
    @Test func engineDuel_handsOverTheChancesOfTheBetterEngineAndChangesNothing() throws {
        try withScratchCollection("engine-duel") { backend, dir in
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
                from steps, learned
                """,
                in: dir.appendingPathComponent("collection.anki2")
            )
            try backend.openCollection(in: dir)
            let before = try backend.invoke(.studyData)

            let duel = try backend.invoke(.engineDuel(weights: weights.path))
            #expect(duel.verdict == .passed)
            #expect(duel.checks == .init(isEnough: true, isBetter: true, isSteady: true, isCurrent: true))
            #expect(duel.predictions >= 1000 && duel.days >= 30)
            #expect(duel.gain.low > 0 && duel.gain.low < duel.gain.share && duel.gain.share < duel.gain.high)
            #expect(duel.periods.count == 5 && duel.periods.allSatisfy { $0 > 0 })
            #expect(duel.comingBack.answers == 0)
            #expect(duel.sure == .init(answers: 0, recalled: 0, holds: false), "it never says more than 75%")
            #expect(duel.recall.count == 20 && duel.recall[new] == nil)
            #expect(duel.recall.values.allSatisfy { abs($0 - 0.75) < 0.001 })
            #expect(try backend.invoke(.studyData) == before)
        }
    }

    @Test func engineDuel_refusesAFileThatIsNoNetwork() throws {
        try withScratchCollection("engine-duel-bad") { backend, dir in
            let weights = dir.appendingPathComponent("weights.bin")
            #expect(throws: BackendError.self) { try backend.invoke(.engineDuel(weights: weights.path)) }
            try Data("404: Not Found".utf8).write(to: weights)
            #expect(throws: BackendError.self) { try backend.invoke(.engineDuel(weights: weights.path)) }
            try emptyWeights().write(to: weights)
            #expect(try backend.invoke(.engineDuel(weights: weights.path)).verdict == .tooEarly)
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
