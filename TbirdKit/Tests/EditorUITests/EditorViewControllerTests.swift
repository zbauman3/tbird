import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Windows keep their controllers alive in the app. Here, this does.
@MainActor private var controllers: [EditorViewController] = []

@MainActor
private func editor(_ text: String = "") throws -> (EditorSession, NSTextView) {
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let session = EditorSession(document: RichDocument(text: text), undoManager: undoManager)
    let controller = EditorViewController(session: session)
    controllers.append(controller)
    let scrollView = try #require(controller.view as? NSScrollView)
    return (session, try #require(scrollView.documentView as? NSTextView))
}

private let noRange = NSRange(location: NSNotFound, length: 0)

@MainActor
@Test func typingInTheViewRunsCommands() throws {
    let (session, view) = try editor("Hello")
    view.setSelectedRange(NSRange(location: 5, length: 0))
    view.insertText("!", replacementRange: noRange)
    view.insertNewline(nil)
    view.insertText("x", replacementRange: noRange)
    #expect(session.document.text == "Hello!\nx")
    #expect(view.string == "Hello!\nx")
    #expect(view.selectedRange() == NSRange(location: 8, length: 0))
    view.deleteBackward(nil)
    view.deleteBackward(nil)
    #expect(session.document.text == "Hello!")
    view.deleteWordBackward(nil)
    #expect(view.string == session.document.text)
    session.perform(.undo)
    #expect(view.string == "Hello!")
}

@MainActor
@Test func commandsUpdateTheView() throws {
    let (session, view) = try editor("one two")
    session.perform(.select(0..<3))
    session.perform(.toggle(.bold))
    #expect(view.selectedRange() == NSRange(location: 0, length: 3))
    let font = try #require(view.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
    #expect(font.fontDescriptor.symbolicTraits.contains(.bold))
}

@MainActor
@Test func composedTextIsSentWhenFinished() throws {
    let (session, view) = try editor("caf")
    view.setSelectedRange(NSRange(location: 3, length: 0))
    view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: noRange)
    #expect(session.document.text == "caf")
    view.insertText("é", replacementRange: noRange)
    #expect(session.document.text == "café")
    #expect(view.string == "café")
    session.perform(.undo)
    #expect(view.string == "caf")
}

@MainActor
@Test func viewMatchesTheDocumentAfterManyCommands() throws {
    let (session, view) = try editor("start\nend")
    let commands: [EditorCommand] = [
        .insertTable(rows: 2, columns: 3), .insertText("cell"), .moveToCell(.forward), .insertText("a\nb"),
        .insertTableRow(.after), .toggleList(.numbered), .insertText("x"), .insertTableColumn(.before),
        .select(0..<12), .delete(.backward, .character), .selectAll, .toggle(.italic), .undo, .undo, .undo, .redo,
        .select(2..<2), .toggleList(.checklist), .toggleChecked, .insertParagraph, .selectAll, .delete(.backward, .character),
    ]
    for command in commands {
        session.perform(command)
        #expect(view.string == session.document.text, "after \(command)")
        #expect(view.selectedRange() == NSRange(session.selection), "after \(command)")
    }
    #expect(view.textLayoutManager == nil)
}

@MainActor
@Test func typingStaysFastInALongDocument() throws {
    let line = "A paragraph with enough words in it to look like ordinary writing in a long document."
    let (_, view) = try editor(Array(repeating: line, count: 2000).joined(separator: "\n"))
    view.setSelectedRange(NSRange(location: 90_000, length: 0))
    let start = ContinuousClock.now
    for _ in 0..<10 { view.insertText("x", replacementRange: noRange) }
    let each = (ContinuousClock.now - start) / 10
    print("KEYSTROKE", each)
    #expect(each < .milliseconds(100))
}

@MainActor
@Test func copyAndPasteKeepFormatting() throws {
    let (session, view) = try editor("one two")
    session.perform(.select(0..<3))
    session.perform(.toggle(.bold))
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    #expect(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
    #expect(pasteboard.string(forType: .string) == "one")
    session.perform(.select(7..<7))
    #expect(view.readSelection(from: pasteboard))
    #expect(session.document.text == "one twoone")
    #expect(session.document.paragraphs[0].paragraph.runs.last?.format.bold == true)
}
