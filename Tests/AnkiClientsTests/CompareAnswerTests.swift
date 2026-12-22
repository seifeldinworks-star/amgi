import AnkiBackend
import AnkiClients
import Dependencies
import Testing

@Suite struct CompareAnswerTests {
    @Test func theEngineMarksWhatWasTypedWrong() async throws {
        try await withScratchCollection("compare-answer") { backend, _ in
            let html = try await withDependencies { $0.ankiBackend = backend } operation: {
                try await CardRenderingClient.liveValue.compareAnswer("heart", "hearth", false)
            }
            #expect(html.contains("typeBad") || html.contains("typeMissed"))
        }
    }
}
