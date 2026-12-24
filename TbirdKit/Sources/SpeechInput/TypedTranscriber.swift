import Synchronization

/// Delivers typed phrases as if they had been spoken, for development and tests.
public final class TypedTranscriber: Transcriber {
    private let continuation = Mutex<AsyncThrowingStream<SpokenWords, any Error>.Continuation?>(nil)

    public init() {}

    /// Starting again ends the previous stream.
    public func transcribe() -> AsyncThrowingStream<SpokenWords, any Error> {
        AsyncThrowingStream { new in
            continuation.withLock { current in
                current?.finish()
                current = new
            }
        }
    }

    /// Returns `false` if nothing is listening.
    @discardableResult
    public func say(_ phrase: String) -> Bool { send(.phrase(phrase)) }

    /// Delivers words that are still being typed.
    public func start(saying words: String) { send(.unfinished(words)) }

    @discardableResult
    private func send(_ words: SpokenWords) -> Bool {
        continuation.withLock { current in
            guard let current else { return false }
            if case .terminated = current.yield(words) { return false }
            return true
        }
    }
}
