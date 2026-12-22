import Testing
@testable import AnkiBackend
@testable import AnkiProtoBridge

@Suite struct SyncProgressLiveTests {
    @Test func progressIsEmptyWhileNothingSyncs() throws {
        try withScratchCollection("sync-progress") { backend, _ in
            let progress = try backend.invoke(.syncProgress)
            #expect(progress == nil)
        }
    }
}
