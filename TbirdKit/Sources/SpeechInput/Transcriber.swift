/// A source of transcribed speech. Each speech-to-text engine conforms to this protocol.
public protocol Transcriber: Sendable {
    /// Starts transcribing. Finished phrases arrive in the order they were spoken.
    /// The stream finishes when transcription ends and throws if the engine fails.
    func transcribe() -> AsyncThrowingStream<SpokenWords, any Error>
}

public enum SpokenWords: Hashable, Sendable {
    /// Everything heard since the last phrase. It is only good for showing, because each new one
    /// replaces the one before it, and any word can still change. Engines may leave these out.
    case unfinished(String)
    /// A finished phrase. It never changes, and it replaces the unfinished words before it.
    case phrase(String)
    /// Punctuation that the engine adds to the end of the last phrase, after that was delivered. Nobody
    /// said it. Engines that decide on punctuation right away do not need this.
    case ending(String)
}
