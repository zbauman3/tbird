import Speech
import Testing

private struct FakeTranscriber: SpeechTranscriber {
    let phrases: [String]

    func transcribe() -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            phrases.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }
}

@Test func transcriberDeliversPhrasesInOrder() async throws {
    var received: [String] = []
    for try await phrase in FakeTranscriber(phrases: ["Hello,", "world!"]).transcribe() {
        received.append(phrase)
    }
    #expect(received == ["Hello,", "world!"])
}
