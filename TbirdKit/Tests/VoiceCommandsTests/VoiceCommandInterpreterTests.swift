import EditorCore
import Testing
import VoiceCommands

@Test func spokenPhraseBecomesDocumentText() {
    var content = EditorContent()
    content.perform(VoiceCommandInterpreter().command(for: "Hello, world!"))
    #expect(content.text == "Hello, world!")
}
