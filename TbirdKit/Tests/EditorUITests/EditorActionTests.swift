import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
struct EditorActionTests {
    private let session = EditorSession(document: RichDocument(text: "one two"))
    private let editor: EditorViewController
    private let window: NSWindow

    init() {
        editor = EditorViewController(session: session)
        window = NSWindow(contentViewController: editor)
        window.makeFirstResponder(editor.textView)
    }

    private func key(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    @Test func everyActionHasItsOwnIDAndATarget() {
        #expect(Set(EditorAction.all.map(\.id)).count == EditorAction.all.count)
        for action in EditorAction.all {
            guard case .action(let selector) = action.item.job else { continue }
            #expect([editor.textView, editor, NSApplication.shared].contains { $0.responds(to: selector) }, "\(action.id)")
        }
    }

    /// People have saved these. If one is missing, add it to `EditorAction.renamed`. New ones can be added here.
    @Test func savedActionsStillExist() throws {
        let saved = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "SavedActions.txt"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
        #expect(saved.count > 100)
        for id in saved { #expect(EditorAction.with(id: id) != nil, "\(id)") }
        let missing = EditorAction.all.map(\.id).filter { !saved.contains($0) }
        #expect(missing.isEmpty, "Add these to SavedActions.txt: \(missing.joined(separator: "\n"))")
    }

    @Test func actionsRunInTheEditor() throws {
        func action(_ id: String) throws -> EditorAction { try #require(EditorAction.with(id: id)) }
        #expect(try editor.perform(action("Select/Word")))
        #expect(session.selection == 0..<3)
        #expect(try editor.perform(action("Format/Font/Bold")) && session.isOn(.bold))
        #expect(try editor.perform(action("Move/Down One Line")))
        #expect(session.selection.isEmpty)
        // Outside of a table.
        #expect(try !editor.perform(action("Table/Delete Rows")))
        #expect(try action("Move/Down One Line").repeats && action("Edit/Undo").repeats && !action("Format/Font/Bold").repeats)
    }

    @Test func takenKeysDoNotReachTheText() throws {
        var isTaken = true, seen = 0
        editor.interceptKey = { _ in seen += 1; return isTaken }
        editor.textView.keyDown(with: try key("x", code: 7))
        #expect(session.document.paragraphs[0].paragraph.text == "one two" && seen == 1)
        #expect(try editor.textView.performKeyEquivalent(with: key("b", code: 11, .command)) && seen == 2)
        // Something else in the window has the keyboard, such as the box for the font.
        window.makeFirstResponder(nil)
        _ = try editor.textView.performKeyEquivalent(with: key("b", code: 11, .command))
        #expect(seen == 2)
        window.makeFirstResponder(editor.textView)
        isTaken = false
        editor.textView.keyDown(with: try key("x", code: 7))
        #expect(session.document.paragraphs[0].paragraph.text == "xone two")
    }

    @Test func takenKeysFinishAnAccent() throws {
        editor.textView.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.textView.hasMarkedText())
        editor.interceptKey = { _ in true }
        editor.textView.keyDown(with: try key("e", code: 14))
        #expect(!editor.textView.hasMarkedText() && session.document.paragraphs[0].paragraph.text == "´one two")
    }
}
