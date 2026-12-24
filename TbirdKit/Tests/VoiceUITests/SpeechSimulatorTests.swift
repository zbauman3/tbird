import EditorCore
import SpeechInput
import Testing
@testable import VoiceCommands
@testable import VoiceUI

/// Typed phrases take the whole way that spoken ones will: transcriber, voice session, editor.
@MainActor
@Test func typedPhrasesReachTheDocument() async throws {
    let editor = EditorSession()
    let transcriber = TypedTranscriber()
    let voice = VoiceSession(editor: editor) { transcriber.transcribe() }
    let model = SpeechSimulator(target: { .init(name: "Test", voice: voice, transcriber: transcriber) }).model
    model.update()
    voice.startListening()
    for phrase in ["hello world", "start commands", "select the last word", "bold"] {
        model.text = phrase
        model.send()
        #expect(model.text.isEmpty)
    }
    for _ in 0..<300 where voice.log.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(editor.document.text == "hello world")
    #expect(editor.selectedText == "world")
    #expect(editor.isOn(.bold))
    #expect(model.testLines == "select the last word => select.unit | word last\nbold => change.style.bold")
}
