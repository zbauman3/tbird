import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Whole words leave one space behind when they are cut, and get spaces where they are pasted.
@MainActor
struct SmartCopyPasteTests {
    let session: EditorSession
    let view: EditorTextView
    let window: NSWindow
    let pasteboard = NSPasteboard.withUniqueName()

    init() {
        // Otherwise, everything in a test would be one step.
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        session = EditorSession(document: RichDocument(text: "One two three. Four"), undoManager: undoManager)
        let controller = EditorViewController(session: session)
        window = NSWindow(contentViewController: controller)
        window.setContentSize(NSSize(width: 700, height: 400))
        view = controller.textView
        view.smartInsertDeleteEnabled = true
    }

    @Test func deletingADoubleClickedWord() {
        // What a double-click does. Real mouse events end the test process without an error.
        view.setSelectedRange(NSRange(location: 4, length: 3))
        view.selectionGranularity = .selectByWord
        #expect(session.selectedText == "two")
        view.deleteBackward(nil)
        #expect(session.document.text == "One three. Four")
    }

    @Test func deletingLettersKeepsTheSpaces() {
        session.perform(.select(4..<7))
        view.deleteBackward(nil)
        #expect(session.document.text == "One  three. Four")
    }

    @Test func cutWordsKeepTheirDistance() {
        defer { pasteboard.releaseGlobally() }
        session.perform(.select(4..<7))
        #expect(view.cutSelection(to: pasteboard, byWord: true))
        #expect(session.document.text == "One three. Four")
        session.perform(.select(15..<15))
        #expect(view.readSelection(from: pasteboard))
        #expect(session.document.text == "One three. Four two")
        session.perform(.select(4..<4))
        #expect(view.readSelection(from: pasteboard))
        #expect(session.document.text == "One two three. Four two")
        session.perform(.undo)
        #expect(session.document.text == "One three. Four two", "The spaces are part of the same step")
        session.perform(.select(9..<9))
        #expect(view.pastePlainText(from: pasteboard, matchingDestination: true))
        #expect(session.document.text == "One three two. Four two")
    }

    @Test func partsOfWordsArePastedAsTheyAre() {
        defer { pasteboard.releaseGlobally() }
        session.perform(.select(4..<6))
        #expect(view.copySelection(to: pasteboard, byWord: true))
        session.perform(.select(3..<3))
        #expect(view.readSelection(from: pasteboard))
        #expect(session.document.text == "Onetw two three. Four")
    }

    @Test func canBeTurnedOff() {
        defer { pasteboard.releaseGlobally() }
        view.smartInsertDeleteEnabled = false
        defer { view.smartInsertDeleteEnabled = true }
        session.perform(.select(4..<7))
        #expect(view.cutSelection(to: pasteboard, byWord: true))
        #expect(session.document.text == "One  three. Four")
        session.perform(.select(3..<3))
        #expect(view.readSelection(from: pasteboard))
        #expect(session.document.text == "Onetwo  three. Four")
    }
}
