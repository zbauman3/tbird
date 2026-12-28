import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
struct ReadOnlyTests {
    private let document = RichDocument([.paragraph(Paragraph("one two")), .table(Table(rows: 2, columns: 2)), .paragraph(Paragraph("three"))])
    private let session: EditorSession
    private let editor: EditorViewController

    init() {
        session = EditorSession(document: document, isReadOnly: true)
        editor = EditorViewController(session: session)
    }

    @Test func commandsReadButNeverChange() {
        for command: EditorCommand in [
            .insertText("x"), .insertParagraph, .delete(.backward, .character), .toggle(.bold), .setLink("example.com"), .toggleList(.bulleted),
            .replaceAll(FindQuery("one"), with: "x"), .insertTable(rows: 1, columns: 1),
        ] {
            session.perform(.selectAll)
            #expect(!session.canPerform(command) && !session.perform(command))
        }
        #expect(session.perform(.find(FindQuery("two"), .forward)))
        #expect(session.selectedText == "two")
        // Past the last cell, this would add a row.
        session.perform(.select(9..<9))
        #expect(!session.perform(.moveToCell(.forward)))
        #expect(session.document == document)
    }

    @Test func theTextViewTakesNoTextButCanCopy() throws {
        let view = editor.textView, pasteboard = NSPasteboard(name: NSPasteboard.Name("tbird-read-only-tests"))
        defer { pasteboard.releaseGlobally() }
        #expect(!view.isEditable && view.isSelectable && view.acceptableDragTypes.isEmpty)
        view.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        #expect(session.document == document && view.string == document.text)
        view.setSelectedRange(NSRange(location: 0, length: 3))
        #expect(view.copySelection(to: pasteboard, byWord: false))
        #expect(pasteboard.string(forType: .string) == "one")
    }

    @Test func menusOnlyOfferWhatWorks() {
        session.perform(.select(9..<9))
        func isOn(_ action: Selector) -> Bool { editor.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: "")) }
        #expect(session.selectedCells != nil)
        for action in [
            #selector(EditorViewController.editLink(_:)), #selector(EditorViewController.chooseRowHeight(_:)), #selector(EditorViewController.evenOutColumns(_:)),
            #selector(EditorViewController.chooseLineSpacing(_:)), #selector(EditorViewController.chooseTableSize(_:)),
        ] { #expect(!isOn(action)) }
        #expect(isOn(#selector(EditorViewController.zoomIn(_:))) && isOn(#selector(EditorViewController.showWordCount(_:))))
    }
}
