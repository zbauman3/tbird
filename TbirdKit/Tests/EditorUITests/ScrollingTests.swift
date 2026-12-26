import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// The view follows the cursor while someone writes, but not while something else changes the document.
@MainActor
@Suite struct ScrollingTests {
    private let session: EditorSession
    private let controller: DocumentViewController
    private let window: NSWindow
    private var view: EditorTextView { controller.editor.textView }
    private var clip: NSClipView { (controller.editor.view as! NSScrollView).contentView }

    init() {
        session = EditorSession(document: RichDocument(text: Array(repeating: "A line of text", count: 100).joined(separator: "\n")))
        controller = DocumentViewController(session: session)
        window = NSWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        window.styleMask.insert(.fullSizeContentView)
        window.setContentSize(NSSize(width: 900, height: 500))
        window.layoutIfNeeded()
    }

    /// Whether the line with the cursor is on screen, and not behind a bar.
    private var showsCursor: Bool {
        let cursor = view.convert(window.convertFromScreen(view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)), from: nil)
        let insets = clip.contentInsets
        let top = clip.bounds.minY + insets.top, bottom = clip.bounds.maxY - insets.bottom
        return cursor.minY >= top - 1 && cursor.maxY <= bottom + 1
    }

    private func scrollToTop() { clip.scroll(to: NSPoint(x: 0, y: -clip.contentInsets.top)) }

    private func type(_ text: String) { view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }

    @Test(arguments: [false, true])
    func newLinesStayOnScreen(atEnd: Bool) {
        let position = atEnd ? session.document.length : 200
        session.perform(.select(position..<position))
        #expect(showsCursor)
        for line in 0..<40 {
            view.insertNewline(nil)
            #expect(showsCursor, "Return \(line)")
            type("x")
            #expect(showsCursor, "Letter \(line)")
        }
    }

    @Test func wrappedLinesStayOnScreen() {
        session.perform(.select(session.document.length..<session.document.length))
        for word in 0..<400 {
            for letter in "words " { type(String(letter)) }
            #expect(showsCursor, "Word \(word)")
        }
    }

    @Test func writingGoesBackToTheCursor() {
        session.perform(.select(session.document.length..<session.document.length))
        for write in [{ type("x") }, { view.deleteBackward(nil) }, { _ = session.perform(.insertText("Spoken words")) }, { _ = session.perform(.undo) }] {
            scrollToTop()
            #expect(!showsCursor)
            write()
            #expect(showsCursor)
        }
    }

    /// AI apps change text this way, and people may be reading something else.
    @Test func changesElsewhereDoNotScroll() {
        session.perform(.select(session.document.length..<session.document.length))
        scrollToTop()
        let place = clip.bounds.origin
        session.perform(.replaceText([TextReplacement(0..<1, with: "Another")]))
        #expect(clip.bounds.origin == place)
        session.perform(.replaceBlocks([BlockReplacement(3..<4, with: [.paragraph(Paragraph("New"))])]))
        #expect(clip.bounds.origin == place)
        session.perform(.undo)
        #expect(clip.bounds.origin == place)
    }
}
