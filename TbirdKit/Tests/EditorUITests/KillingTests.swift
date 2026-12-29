import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Every result is what a plain `NSTextView` does on macOS 27.3, besides the last ones. It mixes up the order there.
@MainActor
@Test(arguments: [
    (["deleteToEndOfParagraph:"], "one two\nthree\nfive four"),
    (["deleteToEndOfParagraph:", "deleteToEndOfParagraph:"], "one two\nthreefive four\n"),
    (["deleteToEndOfParagraph:", "moveLeft:", "deleteToEndOfParagraph:"], "one two\nthre\nfivee"),
    (["deleteToBeginningOfLine:", "deleteToBeginningOfLine:"], "one two\n four\nfivethree"),
    (["moveWordLeftAndModifySelection:", "deleteToEndOfLine:"], "one two\n four\nfivethree"),
    (["setMark:", "moveWordLeft:", "deleteToMark:"], "one two\n four\nfivethree"),
    (["moveLeft:", "deleteToEndOfParagraph:", "deleteToBeginningOfLine:"], "one two\n\nfivethree four"),
    (["moveLeft:", "deleteToBeginningOfLine:", "deleteToEndOfParagraph:"], "one two\n\nfivethree four"),
])
func whatControlKDeletesComesBackWithControlY(keys: [String], text: String) {
    let session = EditorSession(document: RichDocument(text: "one two\nthree four\nfive")), controller = EditorViewController(session: session)
    let window = NSWindow(contentViewController: controller)
    session.perform(.select(13..<13))
    for key in keys + ["moveToEndOfDocument:", "yank:"] { controller.textView.doCommand(by: Selector(key)) }
    #expect(session.document.text == text)
    #expect(controller.textView.string == text)
    window.close()
}
