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

@Test func typedPhrasesArriveLikeSpokenOnes() async throws {
    let transcriber = TypedTranscriber()
    #expect(!transcriber.say("nobody listens yet"))
    let first = transcriber.transcribe()
    #expect(transcriber.say("one"))
    let second = transcriber.transcribe()
    #expect(transcriber.say("two"))
    var iterator = first.makeAsyncIterator()
    #expect(try await iterator.next() == "one")
    #expect(try await iterator.next() == nil, "Listening again ends the first stream")
    var other = second.makeAsyncIterator()
    #expect(try await other.next() == "two")
}
