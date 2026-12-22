@testable import AnkiClients
import AnkiSync
import Foundation
import Testing

struct MacMediaExchangeTests {
    @Test func newAndNewerFilesTravelAndDeletedOnesStayAway() {
        let mine = files(("same", 1, 5), ("mine", 1, 5), ("gone on mac", 1, 5), ("i am newer", 2, 9), ("mac is newer", 2, 5), ("time only", 1, 5), ("photo.jpg", 1, 5))
        let theirs = files(("same", 1, 5), ("theirs", 1, 5), ("gone here", 1, 5), ("i am newer", 1, 5), ("mac is newer", 1, 9), ("time only", 1, 9), ("Photo.jpg", 1, 5))
        let known: Set = ["same", "gone on mac", "gone here", "i am newer", "mac is newer", "time only", "Photo.jpg"]

        let plan = MacMediaExchange.plan(mine: mine, theirs: theirs, known: known)

        #expect(Set(plan.download.map(\.name)) == ["theirs", "mac is newer"])
        #expect(Set(plan.upload.map(\.name)) == ["mine", "i am newer"])
        #expect(plan.compare == ["time only"])
    }

    @Test func batchesKeepEveryFileAndStaySmall() {
        let sizes = [1, 31_999_999, 1, 40_000_000, 5] + Array(repeating: 0, count: 450)
        let batches = MacMediaExchange.batches(sizes) { $0 }
        #expect(batches.flatMap { $0 } == sizes)
        #expect(batches.allSatisfy { $0.count <= 200 && ($0.count == 1 || $0.reduce(0, +) <= 32_000_000) })
        #expect(batches.count == 6)
    }

    @Test func anotherMacStartsWithoutKnownFiles() {
        let record = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        MacMediaExchange.remember(["a.jpg"], in: record, for: "one")
        #expect(MacMediaExchange.known(in: record, for: "one") == ["a.jpg"])
        #expect(MacMediaExchange.known(in: record, for: "two").isEmpty)
    }

    private func files(_ entries: (String, Int, Int)...) -> MacMediaExchange.Files {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.0, .init(name: $0.0, size: $0.1, changed: $0.2)) })
    }
}
