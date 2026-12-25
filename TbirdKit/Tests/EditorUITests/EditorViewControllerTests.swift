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

/// The view only draws what changed. The result has to look as if all of it had been drawn.
@MainActor
@Test func viewLooksLikeTheDocumentAfterRandomCommands() throws {
    var state: UInt64 = 5
    func random(_ limit: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(limit))
    }
    let lines = (0..<12).map { "Line \($0) with some words" }
    let (session, view) = try editor(lines.joined(separator: "\n"))
    let commands: [EditorCommand] = [
        .insertText("x"), .insertText("a\nb"), .toggle(.bold), .toggleList(.numbered), .toggleList(.bulleted), .insertTable(rows: 2, columns: 2),
        .insertParagraph, .delete(.backward, .word), .undo, .undo, .redo, .formatParagraphs(.alignment(.center)), .formatText(.fontSize(22)),
        .replaceAll(FindQuery("with"), with: "without"), .replaceAll(FindQuery("some"), with: "so"), .formatParagraphs(.style(.heading2)),
        .formatText(.link("https://example.com")), .insertTableRow(.after), .deleteTableRows, .formatCells(.background(DocumentColor(red: 1, green: 0, blue: 0))),
    ]
    for step in 0..<250 {
        let a = random(session.document.length + 1), b = random(3) == 0 ? random(session.document.length + 1) : a
        session.perform(.select(min(a, b)..<max(a, b)))
        let command = commands[random(commands.count)]
        session.perform(command)
        let storage = try #require(view.textStorage), expected = DocumentRenderer().render(session.document)
        try #require(storage.string == expected.string, "after \(command), step \(step)")
        for (index, difference) in differences(storage, expected).enumerated() where index < 3 {
            Issue.record("after \(command), step \(step): \(difference)")
        }
    }
}

/// Only the paragraphs around unfinished text are drawn again. Everything has to look as before.
@MainActor
@Test func unfinishedTextLeavesNothingBehind() throws {
    let (session, view) = try editor("One line\nand another one\n\nthe last")
    session.perform(.select(0..<20))
    session.perform(.toggleList(.numbered))
    session.perform(.select(26..<26))
    session.perform(.insertTable(rows: 2, columns: 2))
    session.perform(.insertText("in a cell"))
    let before = session.document
    for start in 0...before.length {
        for end in [start, min(start + 3, before.length), min(start + 14, before.length)] {
            session.perform(.select(start..<end))
            view.showSpeech(" some words")
            view.showSpeech(" other words")
            view.showSpeech(nil)
            view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: noRange)
            view.setMarkedText("", selectedRange: NSRange(), replacementRange: noRange)
            try #require(session.document == before)
            #expect(session.selection == start..<end)
            let storage = try #require(view.textStorage), expected = DocumentRenderer().render(before)
            try #require(storage.string == expected.string, "at \(start) to \(end)")
            for difference in differences(storage, expected).prefix(3) { Issue.record("at \(start) to \(end): \(difference)") }
        }
    }
}

/// Where two texts look different. Tables are new objects each time, so only what they look like counts.
@MainActor
private func differences(_ a: NSAttributedString, _ b: NSAttributedString) -> [String] {
    func look(_ text: NSAttributedString, _ position: Int) -> [String: String] {
        text.attributes(at: position, effectiveRange: nil).reduce(into: [:]) { result, item in
            if let style = item.value as? NSParagraphStyle {
                let cells = style.textBlocks.map { block in
                    let cell = block as? NSTextTableBlock
                    return "\(cell?.startingRow ?? -1) \(cell?.startingColumn ?? -1) \(cell?.table.numberOfColumns ?? -1) \(block.backgroundColor?.description ?? "")"
                }
                result[item.key.rawValue] = "\(style.alignment.rawValue) \(style.headIndent) \(style.firstLineHeadIndent) \(style.paragraphSpacing) \(style.lineHeightMultiple) \(cells)"
            } else {
                result[item.key.rawValue] = (item.value as? MarkerBox).map { "\($0.marker)" } ?? "\(item.value)"
            }
        }
    }
    return (0..<a.length).compactMap { look(a, $0) == look(b, $0) ? nil : "\($0): \(look(a, $0)) instead of \(look(b, $0))" }
}

/// What the find bar does for Replace All.
@MainActor
@Test func replacingEveryMatchIsOneFastStep() throws {
    let count = 3000
    let (session, view) = try editor((0..<count).map { "Line \($0) has one word" }.joined(separator: "\n"))
    let before = session.document
    let places = session.document.matches(for: FindQuery("word")).map { NSValue(range: NSRange($0)) }
    let time = ContinuousClock().measure { _ = view.shouldChangeText(inRanges: places, replacementStrings: places.map { _ in "phrase" }) }
    #expect(session.document.matches(for: FindQuery("phrase")).count == count)
    #expect(view.string == session.document.text)
    #expect(time < .seconds(2), "\(time)")
    session.perform(.undo)
    #expect(session.document == before)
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

/// The marker of an empty last line is drawn in its own way, because there is no character to carry it.
/// It must not move when text is added.
@MainActor
@Test(arguments: [
    (EditorCommand.toggleList(.bulleted), nil), (.toggleList(.numbered), nil), (.toggleList(.checklist), nil),
    (.toggleList(.bulleted), EditorCommand.formatParagraphs(.lineSpacing(2))), (.toggleList(.bulleted), .formatText(.fontSize(28))),
])
func markerStaysWhenTextIsAdded(list: EditorCommand, format: EditorCommand?) throws {
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let session = EditorSession(document: RichDocument(text: ""), undoManager: undoManager)
    let controller = EditorViewController(session: session)
    controllers.append(controller)
    controller.view.frame = NSRect(x: 0, y: 0, width: 500, height: 400)
    let window = NSWindow(contentViewController: controller)
    window.isReleasedWhenClosed = false
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    /// Where something is drawn left of the text on the last line, in pixels.
    func marker() throws -> NSRect {
        let layoutManager = try #require(view.layoutManager as? EditorLayoutManager), container = try #require(view.textContainer)
        layoutManager.ensureLayout(for: container)
        let line = try #require(layoutManager.markerRect(forParagraphAt: session.selectedParagraphs[0].start)).offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let scale = CGFloat(image.pixelsWide) / view.bounds.width
        let background = try #require(image.colorAt(x: 1, y: 1))
        var result = NSRect.null
        for y in Int(line.minY * scale)..<min(Int(line.maxY * scale), image.pixelsHigh) {
            for x in 0..<Int((line.maxX - 3) * scale) where image.colorAt(x: x, y: y) != background {
                result = result.union(NSRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return result
    }
    session.perform(list)
    if let format { session.perform(format) }
    for line in 1...3 {
        let empty = try marker()
        session.perform(.insertText("milk"))
        let filled = try marker()
        #expect(!empty.isNull && empty == filled, "line \(line): \(empty) \(filled)")
        // "New line" by voice shows the line break before it is in the document.
        controller.showSpeech("\n")
        view.display()
        controller.showSpeech(nil)
        view.insertNewline(nil)
    }
}

/// An empty list item at the end keeps its marker and its indent while the cursor is elsewhere.
@MainActor
@Test func lastMarkerStaysWhenTheCursorLeaves() throws {
    let item = ParagraphFormat(list: ListItem(.bulleted))
    let session = EditorSession(document: RichDocument([.paragraph(Paragraph("top")), .paragraph(Paragraph("", format: item))]))
    let controller = EditorViewController(session: session)
    controllers.append(controller)
    controller.view.frame = NSRect(x: 0, y: 0, width: 500, height: 400)
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    let layoutManager = try #require(view.layoutManager as? EditorLayoutManager), container = try #require(view.textContainer)
    func marker() -> NSRect? {
        layoutManager.ensureLayout(for: container)
        return layoutManager.lastLineMarker == nil ? nil : layoutManager.markerRect(forParagraphAt: 4)
    }
    session.perform(.select(4..<4))
    let selected = try #require(marker())
    session.perform(.select(0..<0))
    #expect(marker() == selected)
}

/// Edit > Undo reaches the undo manager while spoken words are only on screen.
@MainActor
@Test func undoWhileWordsAreUnfinished() throws {
    let session = EditorSession(document: RichDocument(text: "one"))
    let controller = EditorViewController(session: session)
    controllers.append(controller)
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    session.perform(.select(3..<3))
    session.perform(.insertText(" two"))
    controller.showSpeech("hello")
    session.undoManager.undo()
    #expect(session.document.text == "one")
    #expect(view.string == "one")
    controller.showSpeech(nil)
    #expect(view.string == "one")
}

/// What the Font panel does when another typeface of the same family is chosen there.
@MainActor
@Test func fontPanelChangesWeights() throws {
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let session = EditorSession(document: RichDocument(text: "word"), undoManager: undoManager)
    let controller = EditorViewController(session: session)
    controllers.append(controller)
    let view = try #require((controller.view as? NSScrollView)?.documentView as? EditorTextView)
    session.perform(.selectAll)
    let old = NSFont.systemFont(ofSize: 14)
    view.applyFont(.systemFont(ofSize: 20, weight: .light), insteadOf: old)
    #expect(session.visibleFormat.fontWeight == .light)
    #expect(session.visibleFormat.fontSize == 20)
    view.applyFont(.systemFont(ofSize: 14, weight: .bold), insteadOf: old)
    #expect(session.isOn(.bold))
    #expect(session.visibleFormat.fontWeight == nil)
    session.perform(.undo)
    #expect(!session.isOn(.bold) && session.visibleFormat.fontWeight == .light)
    session.perform(.undo)
    #expect(session.document == RichDocument(text: "word"))
}

/// Otherwise, colored text is laid out again with every key.
@Test func sameColorsAreEqual() {
    let color = DocumentColor(red: 0.5, green: 0, blue: 0)
    #expect(NSColor.legible(color) == NSColor.legible(color))
    #expect(NSColor.legible(color) != NSColor.legible(DocumentColor(red: 0, green: 0, blue: 0.5)))
}
