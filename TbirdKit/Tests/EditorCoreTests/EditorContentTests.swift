import EditorCore
import Testing

@Test func appendTextAddsToTheEnd() {
    var content = EditorContent(text: "Hello")
    content.perform(.appendText(", world!"))
    #expect(content.text == "Hello, world!")
}
