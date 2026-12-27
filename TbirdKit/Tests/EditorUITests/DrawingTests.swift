import AppKit
import Testing
@testable import EditorCore
@testable import EditorUI

@MainActor
@Suite struct DrawingTests {
    /// The system finds out how many shapes such characters take only while it lays out the text. With an emoji
    /// further on, that once ended the app.
    @Test(arguments: ["ﬁ", "नि", "ﬁ and ﬁ and ﬁ"])
    func drawsAChangeThatTakesMoreShapesThanCharacters(text: String) throws {
        let session = EditorSession(document: RichDocument([.paragraph(Paragraph("-abc")), .paragraph(Paragraph()), .paragraph(Paragraph("Dr. Who éß😀"))]))
        let controller = EditorViewController(session: session), view = controller.textView
        let window = NSWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        try draw(view)
        // Away from the cursor, because scrolling to it lays the text out, too.
        view.setSelectedRange(NSRange(location: session.document.length - 5, length: 0))
        try draw(view)
        session.perform(.replaceBlocks([BlockReplacement(0..<1, with: [.paragraph(Paragraph(text))])]))
        try draw(view)
        #expect(view.string == text + "\n\nDr. Who éß😀")
    }

    private func draw(_ view: NSView) throws {
        let picture = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
    }
}
