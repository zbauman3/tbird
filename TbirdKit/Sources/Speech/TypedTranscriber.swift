import Synchronization

/// Delivers typed phrases as if they had been spoken, for development and tests.
public final class TypedTranscriber: SpeechTranscriber {
    private let continuation = Mutex<AsyncThrowingStream<String, any Error>.Continuation?>(nil)

    public init() {}

    /// Starting again ends the previous stream.
    public func transcribe() -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { new in
            continuation.withLock { current in
                current?.finish()
                current = new
            }
        }
    }

    /// Returns `false` if nothing is listening.
    @discardableResult
    public func say(_ phrase: String) -> Bool {
        continuation.withLock { current in
            guard let current else { return false }
            if case .terminated = current.yield(phrase) { return false }
            return true
        }
    }
}
