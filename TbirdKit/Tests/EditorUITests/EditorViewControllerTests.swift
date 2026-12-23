import AppKit
import EditorCore
import EditorUI
import Testing

@MainActor
@Test func editorShowsItsContent() throws {
    let controller = EditorViewController(content: EditorContent(text: "Hello, world!"))
    let scrollView = try #require(controller.view as? NSScrollView)
    let textView = try #require(scrollView.documentView as? NSTextView)
    #expect(textView.string == "Hello, world!")

    textView.string = "Edited"
    #expect(controller.content.text == "Edited")
}
