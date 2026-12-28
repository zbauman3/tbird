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

    /// The line at the top of the window, below the bar.
    private func topLine() -> String {
        let point = NSPoint(x: clip.bounds.midX, y: clip.bounds.minY + clip.contentInsets.top + 20)
        let text = view.string as NSString
        return text.substring(with: text.paragraphRange(for: NSRange(location: view.characterIndexForInsertion(at: point), length: 0)))
    }

    /// Longer text, larger text, and a narrower window all push down what comes after.
    @Test func changesAboveLeaveTheTextInPlace() {
        let words = String(repeating: " and some more words that wrap around the line", count: 5)
        func lines(_ range: Range<Int>, _ rest: String) -> [Block] { range.map { .paragraph(Paragraph("Line \($0)" + rest)) } }
        session.perform(.replaceBlocks([BlockReplacement(0..<100, with: lines(0..<100, words))]))
        view.textContainer.map { view.layoutManager?.ensureLayout(for: $0) }
        view.scroll(NSPoint(x: 0, y: view.frame.height * 0.7))
        let line = topLine()
        #expect(line.hasPrefix("Line 6") || line.hasPrefix("Line 7"))

        session.perform(.replaceBlocks([BlockReplacement(5..<10, with: lines(5..<10, words + words))]))
        #expect(topLine() == line)
        session.perform(.replaceBlocks([BlockReplacement(20..<30, with: [])]))
        #expect(topLine() == line)
        session.perform(.selectAll)
        session.perform(.formatText(.fontSize(22)))
        #expect(topLine() == line)
        window.setContentSize(NSSize(width: 700, height: 500))
        window.layoutIfNeeded()
        #expect(topLine() == line)
    }

    /// Such as when the edge of the window was dragged, or it went into full screen.
    @Test(arguments: [0, 900] as [CGFloat])
    func theEndOfResizingDoesNotScroll(distance: CGFloat) {
        let text = (0..<200).map { "Paragraph \($0). Some words that go on for a while." }.joined(separator: "\n")
        let content = DocumentViewController(session: EditorSession(document: RichDocument(text: text)))
        let window = NSWindow(contentViewController: content), scrollView = content.editor.view as! NSScrollView, view = content.editor.textView
        window.isReleasedWhenClosed = false
        window.styleMask.insert(.fullSizeContentView)
        window.setContentSize(NSSize(width: 1120, height: 600))
        window.orderBack(nil)
        defer { window.close() }
        window.layoutIfNeeded()
        let clip = scrollView.contentView
        let start = distance - clip.contentInsets.top
        clip.scroll(to: NSPoint(x: 0, y: start))
        #expect(clip.bounds.minY == start)
        for size in [NSSize(width: 1600, height: 900), NSSize(width: 1120, height: 600)] {
            view.viewWillStartLiveResize()
            window.setContentSize(size)
            window.layoutIfNeeded()
            view.viewDidEndLiveResize()
            #expect(abs(clip.bounds.minY - start) < 1)
        }
    }

    /// The system can guess the height of text that was never on screen. Scrolling then stops at a bottom that is not there.
    @Test func theWholeHeightIsKnownFromTheStart() throws {
        let text = (0..<300).map { String(repeating: "Some words that wrap around the line. ", count: $0 % 7) }.joined(separator: "\n")
        let content = DocumentViewController(session: EditorSession(document: RichDocument(text: text)))
        let window = NSWindow(contentViewController: content), view = content.editor.textView
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 900, height: 700))
        window.orderBack(nil)
        defer { window.close() }
        let height = view.frame.height
        view.layoutManager?.ensureLayout(for: try #require(view.textContainer))
        view.sizeToFit()
        #expect(abs(view.frame.height - height) < 2)
    }

    /// Text is laid out as it comes on screen. That once moved the view back in the middle of scrolling, or never ended.
    @Test(arguments: [0.75, 0.9, 1, 1.1, 1.25, 1.75])
    func scrollingDownNeverStopsOrGoesBack(zoom: Double) async throws {
        let before = EditorSettings.store.object(forKey: "Zoom")
        EditorSettings.store.set(zoom, forKey: "Zoom")
        let text = (0..<300).map { "Paragraph \($0). " + String(repeating: "Some words that wrap around the line. ", count: $0 % 7 + 1) }
        let content = DocumentViewController(session: EditorSession(document: RichDocument(text: text.joined(separator: "\n"))))
        let window = NSWindow(contentViewController: content), scrollView = content.editor.view as! NSScrollView
        window.isReleasedWhenClosed = false
        window.styleMask.insert(.fullSizeContentView)
        window.setContentSize(NSSize(width: 1120, height: 720))
        window.orderBack(nil)
        defer { window.close() }
        // Other tests run while this one waits, and they have this setting, too.
        EditorSettings.store.set(before, forKey: "Zoom")
        window.displayIfNeeded()
        #expect(abs(content.editor.zoom - zoom) < 0.001)
        let clip = scrollView.contentView
        for step in 0..<45 {
            let start = clip.bounds.minY
            clip.scroll(to: clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: 120)).origin)
            scrollView.reflectScrolledClipView(clip)
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(5))
            #expect(abs(clip.bounds.minY - start - 120) < 2, "Step \(step)")
        }
        content.editor.textView.sizeToFit()
    }
}
