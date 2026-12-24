import EditorCore
import Testing
import VoiceCommands

@MainActor
@Test func spokenPhraseBecomesDocumentText() {
    let session = EditorSession()
    session.perform(VoiceCommandInterpreter().command(for: "Hello, world!"))
    #expect(session.document.text == "Hello, world!")
}
