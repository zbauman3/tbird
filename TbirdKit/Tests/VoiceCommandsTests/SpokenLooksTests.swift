import EditorCore
import Foundation
import SpeechInput
import Testing
@testable import VoiceCommands

/// Words look as it was set when they were said, and not when they arrive.
@MainActor
@Suite struct SpokenLooksTests {
    let editor = EditorSession()
    let voice: VoiceSession
    private let source: Source

    @MainActor private final class Source {
        var send: AsyncThrowingStream<SpokenWords, any Error>.Continuation?
        var shown: [Run] = []
    }

    init() {
        let source = Source()
        self.source = source
        voice = VoiceSession(editor: editor) { AsyncThrowingStream { source.send = $0 } }
        voice.showUnfinishedText = { words, _ in source.shown = words }
        voice.startListening()
    }

    /// The words, with stars around bold ones.
    private func look(_ runs: [Run]) -> String { runs.map { $0.format.bold == true ? "*\($0.text)*" : $0.text }.joined() }
    private var written: String { look(editor.document.paragraphs(touching: 0..<editor.document.length).flatMap(\.paragraph.runs)) }

    /// Each word is said some seconds after the test began.
    private func starts(_ text: String, _ seconds: [Double], from beginning: SuspendingClock.Instant) -> [WordStart] {
        var position = 0
        return zip(text.split(separator: " "), seconds).map { word, second in
            defer { position += word.count + 1 }
            return WordStart(position: position, time: beginning + .seconds(second))
        }
    }

    private func hear(_ text: String, starts: [WordStart] = []) async throws {
        source.send?.yield(.unfinished(text, starts: starts))
        for _ in 0..<200 where voice.unfinishedWords != text { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func finish(_ text: String, starts: [WordStart] = []) async throws {
        let count = voice.log.count
        source.send?.yield(.phrase(text, starts: starts))
        for _ in 0..<200 where voice.log.count == count { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func boldCountsFromTheWordAfterIt() async throws {
        let start = SuspendingClock.now
        // "Three" was being said, and is not on screen yet.
        try await hear("one two", starts: starts("one two", [-3, -2], from: start))
        editor.perform(.toggle(.bold))
        for _ in 0..<200 where source.shown.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(look(source.shown) == "One two", "They stay on screen as they were")
        let all = starts("one two three four five", [-3, -2, -0.1, 60, 61], from: start)
        try await hear("one two three four five", starts: all)
        #expect(look(source.shown) == "One two three *four five*")
        #expect(voice.documentOnScreen.text == "One two three four five")
        #expect(look(voice.documentOnScreen.paragraphs(touching: 0..<1).flatMap(\.paragraph.runs)) == "One two three *four five*", "Saving shows the same")
        try await finish("one two three four five", starts: all)
        #expect(written == "One two three *four five*")
        #expect(editor.isOn(.bold))
        editor.perform(.undo)
        #expect(editor.document.isEmpty, "It is one step")
    }

    /// The recognizer can finish several phrases long after someone turned on bold.
    @Test func earlierPhrasesKeepTheirLook() async throws {
        let start = SuspendingClock.now
        editor.perform(.toggle(.bold))
        try await finish("one two", starts: starts("one two", [-3, -2], from: start))
        #expect(written == "One two" && editor.isOn(.bold), "Bold still waits for the next word")
        try await finish("three four", starts: starts("three four", [-1, 60], from: start))
        #expect(written == "One two three *four*")
        try await finish("five", starts: starts("five", [61], from: start))
        #expect(written == "One two three *four five*")
    }

    @Test func canChangeSeveralTimesInAPhrase() async throws {
        try await hear("one")
        editor.perform(.toggle(.bold))
        try await hear("one two three")
        editor.perform(.toggle(.bold))
        try await hear("one two three four")
        editor.perform(.toggle(.italic))
        editor.perform(.toggle(.italic))
        // Sources that do not know the time count the words. The last one can still be unfinished.
        try await finish("one two three four five")
        #expect(written == "One *two three *four five")
        #expect(!editor.isOn(.bold))
        try await finish("six")
        #expect(written == "One *two three *four five six")
    }

    @Test func noLineSticksOut() async throws {
        editor.perform(.toggle(.underline))
        try await hear("one")
        editor.perform(.toggle(.underline))
        try await finish("one two")
        let runs = editor.document.paragraphs(touching: 0..<1).flatMap(\.paragraph.runs)
        #expect(runs.map(\.text) == ["One", " two"] && runs.map { $0.format.underline == true } == [true, false])
    }

    @Test func marksLookLikeTheMomentTheyWereSaid() async throws {
        try await hear("we ate")
        editor.perform(.toggle(.bold))
        try await finish("we ate comma then")
        #expect(written == "We ate*, then*")
        try await hear("we left new")
        editor.perform(.toggle(.bold))
        try await finish("we left new line don't stay")
        #expect(editor.document.text == "We ate, then we left\nDon’t stay")
        #expect(written.hasSuffix("we left*Don’t stay"), "Nobody can turn off bold in the middle of a name")
    }

    @Test func aCommaCanReplaceASpaceInAnotherLook() async throws {
        editor.perform(.insertText("Sam "))
        try await hear("comma")
        editor.perform(.toggle(.bold))
        try await finish("comma hello")
        #expect(written == "Sam, *hello*")
    }

    /// Late words go where the cursor is, and look like the text there.
    @Test func anotherPlaceHasItsOwnLook() async throws {
        editor.perform(.insertText("Sam "))
        let start = SuspendingClock.now
        editor.perform(.toggle(.bold))
        editor.perform(.select(0..<0))
        try await finish("dear", starts: starts("dear", [-1], from: start))
        #expect(written == "Dear Sam ")
        editor.perform(.select(0..<4))
        editor.perform(.toggle(.bold))
        editor.perform(.select(4..<4))
        try await finish("old", starts: starts("old", [-1], from: start))
        #expect(written == "*Dear old* Sam ")
    }

    @Test func pausingKeepsTheLooks() async throws {
        try await hear("one two")
        editor.perform(.toggle(.bold))
        try await hear("one two three")
        voice.pause()
        #expect(written == "One two *three*")
        voice.resume()
        try await finish("one two three four")
        #expect(written == "One two *three four*")
    }
}
