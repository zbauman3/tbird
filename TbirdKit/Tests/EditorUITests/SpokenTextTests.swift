import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Words that are still being spoken are shown in the text, but are not part of the document.
@MainActor
struct SpokenTextTests {
    let session = EditorSession()
    let controller: EditorViewController
    let window: NSWindow
    var view: EditorTextView { controller.textView }

    init() {
        controller = EditorViewController(session: session)
        window = NSWindow(contentViewController: controller)
        session.perform(.insertText("Dear Sam"))
        session.endTyping()
    }

    @Test func spokenWordsAreOnlyShown() {
        let usual = view.markedTextAttributes?[.backgroundColor] as? NSColor
        controller.showSpeech(" how")
        controller.showSpeech(" how are you")
        #expect(view.markedTextAttributes?[.backgroundColor] == nil, "The system would make it yellow while the window is not in front")
        #expect(view.string == "Dear Sam how are you")
        #expect(session.document.text == "Dear Sam")
        let color = view.textStorage?.attribute(.foregroundColor, at: 12, effectiveRange: nil) as? NSColor
        #expect(color == .secondaryLabelColor)
        let size = (view.textStorage?.attribute(.font, at: 12, effectiveRange: nil) as? NSFont)?.pointSize
        #expect(size == (view.textStorage?.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)?.pointSize)
        // To look at it: SPOKEN_TEXT_IMAGE=<file> swift test --filter spokenWordsAreOnlyShown
        if let path = ProcessInfo.processInfo.environment["SPOKEN_TEXT_IMAGE"], let image = view.bitmapImageRepForCachingDisplay(in: view.visibleRect) {
            view.cacheDisplay(in: view.visibleRect, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
        }
        controller.showSpeech(nil)
        #expect(view.string == "Dear Sam")
        #expect(session.selection == 8..<8)
        #expect(view.markedTextAttributes?[.backgroundColor] as? NSColor == usual, "Accents and Japanese input look as usual")
    }

    /// Table cells came apart, and list markers went away, until the words were finished. The same goes for accents.
    @Test(arguments: [true, false]) func staysInItsCellAndListItem(isSpeech: Bool) throws {
        func expectSameLook(_ selection: Range<Int>, _ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation) throws {
            session.perform(.select(selection))
            let storage = try #require(view.textStorage)
            func look() -> (style: NSParagraphStyle?, hasMarker: Bool) {
                let attributes = storage.attributes(at: selection.lowerBound, effectiveRange: nil)
                return (attributes[.paragraphStyle] as? NSParagraphStyle, attributes[.listMarker] != nil)
            }
            let cell = selection.lowerBound < storage.length ? look().style?.textBlocks : []
            let font = view.typingAttributes[.font] as? NSFont
            if isSpeech {
                controller.showSpeech("words")
            } else {
                view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            #expect(look().style?.textBlocks == cell, comment, sourceLocation: sourceLocation)
            #expect(look().hasMarker == (cell?.isEmpty == true), comment, sourceLocation: sourceLocation)
            #expect(storage.attribute(.font, at: selection.lowerBound, effectiveRange: nil) as? NSFont == font, comment, sourceLocation: sourceLocation)
            if isSpeech { controller.showSpeech(nil) } else { view.setMarkedText("", selectedRange: NSRange(), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
        session.perform(.toggleList(.bulleted))
        try expectSameLook(0..<8, "All of the last list item")
        try expectSameLook(0..<0, "The start of the last list item")
        session.perform(.select(8..<8))
        session.perform(.insertText("\n"))
        try expectSameLook(9..<9, "An empty last list item")
        try expectSameLook(0..<8, "All of another list item")

        session.perform(.insertTable(rows: 2, columns: 2))
        let start = session.selection.lowerBound
        try expectSameLook(start..<start, "An empty cell")
        session.perform(.insertText("abc"))
        try expectSameLook(start..<start + 3, "All of a cell")
        try expectSameLook(start..<start, "The start of a cell")
        session.perform(.select(start..<start + 3))
        session.perform(.formatParagraphs(.style(.heading1)))
        try expectSameLook(start..<start + 3, "A heading in a cell")
        try expectSameLook(start + 4..<start + 4, "Normal text after a heading")
    }

    @Test func finishedWordsReplaceThem() {
        controller.showSpeech(" how are you")
        session.perform(.insertText(" How are you?"))
        #expect(view.string == "Dear Sam How are you?")
        #expect(session.document.text == view.string)
        session.perform(.undo)
        #expect(view.string == "Dear Sam")
    }

    @Test func inTheMiddleAndOverASelection() {
        session.perform(.select(4..<4))
        controller.showSpeech(" old")
        #expect(view.string == "Dear old Sam")
        session.perform(.select(5..<8))
        #expect(view.string == "Dear Sam")
        controller.showSpeech("Ann")
        #expect(view.string == "Dear Ann")
        controller.showSpeech(nil)
        #expect(view.string == "Dear Sam")
        #expect(session.selection == 5..<8, "The selection comes back")
    }

    @Test func typingAndKeysWorkOnTheDocument() {
        controller.showSpeech(" how are")
        view.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.string == "Dear Sam!")
        controller.showSpeech(" how are")
        view.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        #expect(view.string == "Dear Sam!")
        #expect(session.selection == 8..<8)
        controller.showSpeech(" how are")
        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        #expect(session.document.text == "Dear Sa!")
        #expect(view.string == "Dear Sa!")
    }

    @Test func anAccentIsNotInterrupted() {
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        controller.showSpeech(" how are")
        controller.showSpeech(nil)
        #expect(view.string == "Dear Sam´")
        view.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(session.document.text == "Dear Samé")
    }

    @Test func anAccentTakesThePlaceOfSpokenWords() {
        controller.showSpeech(" how are")
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.string == "Dear Sam´")
        controller.showSpeech(" how are you")
        #expect(view.string == "Dear Sam´", "The accent is not interrupted")
        view.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(session.document.text == "Dear Samé")
        #expect(view.string == "Dear Samé")
    }

    /// The words make the text on screen longer than the document. That once crashed when the mouse moved.
    @Test func mouseOverSpokenWordsFindsNothing() throws {
        window.setContentSize(NSSize(width: 700, height: 400))
        controller.showSpeech(" how are you today and tomorrow")
        view.layoutManager?.ensureLayout(for: try #require(view.textContainer))
        for x in stride(from: 0.0, to: 700, by: 10) { #expect(view.tableEdge(at: NSPoint(x: x, y: 32)) == nil) }
        #expect(view.string == "Dear Sam how are you today and tomorrow", "Moving the mouse leaves the words alone")
    }
}
