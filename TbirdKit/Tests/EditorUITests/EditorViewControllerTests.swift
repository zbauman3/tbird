import AppKit
import EditorCore
import Testing
@testable import EditorUI

/// Windows keep their controllers alive in the app. Here, this does.
@MainActor private var controllers: [EditorViewController] = []

@MainActor
private func editor(_ text: String = "") throws -> (EditorSession, EditorTextView) {
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let session = EditorSession(document: RichDocument(text: text), undoManager: undoManager)
    let controller = EditorViewController(session: session)
    controllers.append(controller)
    let scrollView = try #require(controller.view as? NSScrollView)
    return (session, try #require(scrollView.documentView as? EditorTextView))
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

/// Pasting can keep the copied look, drop all formatting, or take on the look of the text around it.
@MainActor
@Test func waysToPaste() throws {
    let (session, view) = try editor("one two")
    session.perform(.select(0..<3))
    session.perform(.toggle(.bold))
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }

    func paste(_ matchingDestination: Bool?) -> TextFormat? {
        let (target, targetView) = (try? editor("ab"))!
        target.perform(.selectAll)
        target.perform(.toggle(.italic))
        target.perform(.formatParagraphs(.style(.heading1)))
        target.perform(.select(1..<1))
        if let matchingDestination {
            #expect(targetView.pastePlainText(from: pasteboard, matchingDestination: matchingDestination))
        } else {
            #expect(targetView.readSelection(from: pasteboard))
        }
        #expect(target.document.text == "aoneb")
        #expect(target.document.paragraphs[0].paragraph.format.style == .heading1)
        let format = target.document.paragraphs[0].paragraph.runs(in: 1..<4).first?.format
        target.perform(.undo)
        #expect(target.document.text == "ab")
        return format
    }
    #expect(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
    let kept = paste(nil), plain = paste(false), matched = paste(true)
    #expect(kept?.bold == true && kept?.italic != true)
    #expect(plain == TextFormat())
    #expect(matched?.bold != true && matched?.italic == true)

    #expect(view.copyPlainText(to: pasteboard))
    #expect(pasteboard.types?.contains(.rtf) == false)
    #expect(pasteboard.string(forType: .string) == "one")
}

@MainActor
@Test func clipboardMenuFollowsTheSelection() throws {
    let (session, view) = try editor("one")
    let menu = CommandMenus.clipboard(for: view)
    let copies = menu.items.filter { ["Copy With Format", "Copy Without Format"].contains($0.accessibilityLabel()) }
    #expect(copies.count == 2)
    menu.update()
    #expect(copies.allSatisfy { !$0.isEnabled })
    session.perform(.selectAll)
    menu.update()
    #expect(copies.allSatisfy { $0.isEnabled })
    // Every way to paste is available whenever there is text to paste.
    let canPaste = NSPasteboard.general.availableType(from: [.string]) != nil
    let pastes = menu.items.filter { $0.accessibilityLabel()?.hasPrefix("Paste With") == true }
    #expect(pastes.count == 3)
    #expect(pastes.allSatisfy { $0.isEnabled == canPaste })
}

/// What "go up" and "go down" do. A long paragraph has several lines on screen.
@MainActor
@Test func linesAreTheOnesOnScreen() throws {
    let text = Array(repeating: "word", count: 200).joined(separator: " ") + "\nend"
    let session = EditorSession(document: RichDocument(text: text), undoManager: UndoManager())
    let controller = EditorViewController(session: session)
    controllers.append(controller)
    controller.view.frame = NSRect(x: 0, y: 0, width: 500, height: 400)
    controller.view.layoutSubtreeIfNeeded()
    session.perform(.select(3..<3))
    #expect(controller.moveLine(.forward))
    let second = session.selection.lowerBound
    #expect(second > 3 && second < 200, "The next line is in the same paragraph")
    #expect(controller.moveLine(.backward))
    #expect(session.selection == 3..<3, "The cursor keeps its column")
    session.perform(.select(0..<0))
    #expect(!controller.moveLine(.backward))
    session.perform(.moveToEdge(.forward, .document, extending: false))
    #expect(!controller.moveLine(.forward))
}
