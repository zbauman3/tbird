import AppKit
import EditorCore
import Testing
@testable import EditorUI

@MainActor
@Suite struct DocumentNoteTests {
    private let session: EditorSession
    private let controller: DocumentViewController
    private var note: DocumentNote { controller.note }

    init() {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        session = EditorSession(document: RichDocument(text: "One\nTwo"), undoManager: undoManager)
        controller = DocumentViewController(session: session)
        _ = controller.view
    }

    private func change() {
        session.perform(.replaceBlocks([BlockReplacement(1..<2, with: [.paragraph(Paragraph("Three"))])]))
        controller.showNote("Changed", about: 4..<9)
    }

    @Test func undoTakesBackTheChangeAndHidesTheNote() {
        change()
        #expect(note.message == "Changed" && note.canUndo)
        note.reveal()
        #expect(session.selection == 0..<0, "Showing the change does not move the cursor")
        note.undo()
        #expect(session.document.text == "One\nTwo")
        #expect(note.message == nil)
    }

    @Test func neverUndoesWhatTheUserWroteAfterwards() async throws {
        note.delay = .milliseconds(50)
        change()
        session.perform(.insertText("x"))
        #expect(note.message == "Changed" && !note.canUndo)
        note.undo()
        #expect(session.document.text == "xOne\nThree")
        // A new change starts over, and the old timer must not hide it.
        change()
        try await Task.sleep(for: .milliseconds(200))
        #expect(note.message == "Changed" && note.canUndo)
        session.perform(.insertText("y"))
        for _ in 0..<100 where note.message != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(note.message == nil)
    }

    @Test func theBarFollowsTheNote() async throws {
        let bar = try #require(controller.splitViewItems.last?.topAlignedAccessoryViewControllers.last as? NoteBarController)
        #expect(bar.isHidden)
        change()
        for _ in 0..<100 where bar.isHidden { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!bar.isHidden)
    }
}
