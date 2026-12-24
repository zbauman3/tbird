import SpeechInput
import Testing

private struct FakeTranscriber: Transcriber {
    let phrases: [String]

    func transcribe() -> AsyncThrowingStream<SpokenWords, any Error> {
        AsyncThrowingStream { continuation in
            phrases.forEach { continuation.yield(.phrase($0)) }
            continuation.finish()
        }
    }
}

@Test func transcriberDeliversPhrasesInOrder() async throws {
    var received: [SpokenWords] = []
    for try await phrase in FakeTranscriber(phrases: ["Hello,", "world!"]).transcribe() {
        received.append(phrase)
    }
    #expect(received == [.phrase("Hello,"), .phrase("world!")])
}

@Test func typedPhrasesArriveLikeSpokenOnes() async throws {
    let transcriber = TypedTranscriber()
    #expect(!transcriber.say("nobody listens yet"))
    let first = transcriber.transcribe()
    #expect(transcriber.say("one"))
    let second = transcriber.transcribe()
    transcriber.start(saying: "tw")
    #expect(transcriber.say("two"))
    var iterator = first.makeAsyncIterator()
    #expect(try await iterator.next() == .phrase("one"))
    #expect(try await iterator.next() == nil, "Listening again ends the first stream")
    var other = second.makeAsyncIterator()
    #expect(try await other.next() == .unfinished("tw"))
    #expect(try await other.next() == .phrase("two"))
}
