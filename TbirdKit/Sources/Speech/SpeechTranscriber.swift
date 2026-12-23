/// A source of transcribed speech. Each speech-to-text engine conforms to this protocol.
public protocol SpeechTranscriber: Sendable {
    /// Starts transcribing and returns finalized phrases in the order they were spoken.
    /// The stream finishes when transcription ends and throws if the engine fails.
    func transcribe() -> AsyncThrowingStream<String, any Error>
}
