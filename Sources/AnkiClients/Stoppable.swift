import AnkiBackend

/// Runs work that `Request.requestAbort` can stop, and throws
/// `CancellationError` when it did.
func stoppable<T: Sendable>(_ work: @Sendable () throws -> T) async throws -> T {
    do {
        return try await backendOffload(work)
    } catch let error as BackendError where error.kind == .interrupted {
        throw CancellationError()
    }
}
